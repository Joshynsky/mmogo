/// §AUTOREAD.REAL_WAITING_AUTO — airtime auto-record, queued Yes import and Undo for RealWaitingRepository
/// (J2 / 0.2.1; split out 0.2.2). A part of real_waiting_repository.dart; no behaviour change.
part of 'real_waiting_repository.dart';

extension RealWaitingAutoRecord on RealWaitingRepository {
  // ------------------------------------------------- airtime auto-record (J2)


  /// The ACTIVE built-in Airtime category of a kind, found by seed key, or null
  /// (then nothing is recorded for that kind and the item waits as today; never a
  /// fallback to the other category).
  Future<int?> _airtimeCategoryFor(bool other) async {
    final row = await ClassificationDao.fetchActiveBySeedKey(await _database(), seedKey: airtimeSeedKey(other));
    return row?.id;
  }

  /// With a switch ON, records every parsed Airtime item of THAT kind that waits
  /// (the user tapped Parse for each). Never touches another type or the other
  /// kind. Inside [_locked].
  Future<void> _autoRecordPending({bool viaLine = false}) async {
    final told = <_AirtimeWritten>[];
    await _autoRecordPendingWork(told);
    // 0.2.3 H3: rows written by the shared line while the app is NOT in front get the phone's "Recorded ... Undo" alert.
    if (viaLine && told.isNotEmpty) await _tellAirtimeAway(told);
  }

  Future<void> _autoRecordPendingWork(List<_AirtimeWritten> told) async {
    final read = _readPaused;
    if (read != null) {
      try {
        _airPaused = await read();
      } catch (_) {
        _airPaused = true; // doubt: paused (the item waits for a tap)
      }
    }
    if (!_airMyselfOn && !_airOtherOn) return;
    try {
      final stored = (await _store.list())
          .where((i) => isAutoRecordEligible(i, myselfOn: _airMyselfOn, otherOn: _airOtherOn))
          .toList();
      for (final item in stored) {
        final cls = await _airtimeCategoryFor(item.parsed!.airtimeOther);
        if (cls == null) {
          _stuck.add(item.id);
          continue;
        }
        final rowId = await _saveInner(item.id, cls);
        if (rowId == null) {
          _stuck.add(item.id);
        } else {
          _stuck.remove(item.id);
          await _markAutomatic(rowId);
          final at = _now();
          final shown = await _trailStore.add(rowId, at); // never throws; a failed write keeps the record
          await _reloadTrail(shown);
          airtime.noteRecorded(AutoRecorded(
              rowId: rowId, amountCents: item.parsed!.amountCents, at: at, airtimeOther: item.parsed!.airtimeOther));
          told.add(_AirtimeWritten(item.id, rowId, item.parsed!.amountCents, item.parsed!.airtimeOther, cls));
        }
      }
    } catch (_) {
      // A failure leaves the item waiting; the user can still Categorize it.
      for (final i in await _store.list().catchError((_) => <WaitingItem>[])) {
        if (isAutoRecordEligible(i, myselfOn: _airMyselfOn, otherOn: _airOtherOn)) _stuck.add(i.id);
      }
    }
  }

  /// 0.2.3 H3: the airtime rows the shared line just wrote, told to Kotlin when the app is NOT in front (a hand-off to a
  /// backgrounded app, or the headless writer). The alert has no name: title "Recorded Ksh 50", text the kind ("For myself" /
  /// "For another number"), button Undo. In front: nothing here (the in-app pill is the notice). Never throws; 1 s at most.
  Future<void> _tellAirtimeAway(List<_AirtimeWritten> written) async {
    final front = _inFront();
    final away = front ? null : _onRecordedAway;
    if (front) {
      // App in front: the in-app pill is the notice; the phone's "Parsed. ... queued for recording" line is stale now.
      for (final w in written) {
        try {
          await _bridge.cancelAlert(w.itemId);
        } catch (_) {}
      }
    }
    if (away == null) return;
    try {
      // The ledger follow-up list of the headless writer (rule counters, summary); the app passes no such callback.
      _onQueuedYes?.call([
        for (final w in written)
          QueuedYesRecorded(itemId: w.itemId, rowId: w.rowId, amountCents: w.amountCents, categoryId: w.categoryId, automatic: true),
      ]);
    } catch (_) {}
    try {
      await away([
        for (final w in written)
          RecordedNotice(
            itemId: w.itemId,
            rowId: w.rowId,
            amountCents: w.amountCents,
            automatic: true,
            category: w.other ? kAirtimeNameOther : kAirtimeNameMyself,
          ),
      ]).timeout(const Duration(seconds: 1));
    } catch (_) {}
  }

  // ------------------------------------------- queued Yes (Ask first, 0.2.1)

  /// 0.2.3 H1 (the shared line): the queued import ALONE, as one step of the repository's own queue ([_locked]), for a
  /// hand-off from Kotlin ([AppLine]) and for the headless writer. It is the very import an ingest runs (marks read,
  /// picked, re-checked, saved through [_saveInner], marks removed AFTER the row is committed, alerts cleared), without
  /// the held-message look. A second call for an entry already imported finds its mark gone: nothing is written twice.
  ///
  /// [deadlineMs] (ms since epoch): when the line reaches this step after it, nothing is done and "late" is answered
  /// (the marks stay stored; the next import takes them). Answers "done" once the import ran (it never throws; a save
  /// that failed keeps its mark), "closed" when the repository is disposed.
  Future<String> importQueuedNow({int? deadlineMs}) => _locked(() async {
        if (_closed) return 'closed';
        if (deadlineMs != null && _now().millisecondsSinceEpoch > deadlineMs) return kLineLate;
        await _importQueuedYes(viaLine: true);
        // 0.2.3 H3: a parsed airtime item that waits is recorded here too (switch on and not paused, read fresh), the same
        // [_autoRecordPending] an ingest runs; its rows are told to Kotlin (alert) when the app is not in front.
        await _refreshAirtimeSwitches();
        await _autoRecordPending(viaLine: true);
        await _publish();
        return kLineDone;
      });

  /// 0.2.3 H2: Undo of ONE row a background write recorded (the "Undo" button of the Recorded alert), as one step of the
  /// repository's own queue ([_locked]), exactly the soft delete the in-app Undo does ([undoQueuedYes]: Recently deleted,
  /// restorable for 1 hour; the person's level is not touched). Only the row [rowId] is touched.
  ///  - "done"   the row was live and is now in Recently deleted;
  ///  - "gone"   no such row, or it already is in Recently deleted: nothing changed (a second tap does nothing);
  ///  - "late"   [deadlineMs] (ms since epoch) had passed when the line reached this step: nothing was done;
  ///  - "closed" the repository is disposed: nothing was done.
  /// Never throws except on a database error (the caller reads an error as "could not undo here").
  Future<String> undoRowNow(int rowId, {int? deadlineMs}) => _locked(() async {
        if (_closed) return 'closed';
        if (deadlineMs != null && _now().millisecondsSinceEpoch > deadlineMs) return kLineLate;
        final db = await _database();
        final row = (await db.query('transactions', columns: ['deleted_at'], where: 'id = ?', whereArgs: [rowId]))
            .firstOrNull;
        if (row == null || row['deleted_at'] != null) return kLineGone;
        await TransactionDao.softDelete(db, id: rowId);
        _onSaved();
        await _reloadTrail();
        return kLineDone;
      });

  /// Records the Yes taps queued on phone alerts while the app was closed, then refreshes the category names
  /// the alert shows. Inside [_locked]. Never throws; a failure leaves the items waiting.
  Future<void> _importQueuedYes({bool viaLine = false}) async {
    if (!_queuedYesOn) return;
    try {
      await _importQueuedYesWork(viaLine).timeout(kQueuedYesBudget);
    } catch (_) {
      // Too slow or failed: the ingest goes on; a mark stays and is tried again at the next ingest.
    }
  }

  Future<void> _importQueuedYesWork(bool viaLine) async {
    try {
      final items = await _store.list();
      // The payee names, read before the import removes the recorded items (the no-tap message names them).
      final payee = {for (final i in items) i.id: i.parsed?.counterpartyLabel};
      final recorded = await _queuedYes.run(items);
      if (recorded.isNotEmpty) {
        for (final r in recorded) {
          await _noteTrail(r.rowId);
        }
        final cb = _onQueuedYes;
        // 0.2.3 H2: a row the shared line wrote while the app is NOT in front (a hand-off to a backgrounded app, or the
        // headless writer) is told to Kotlin, which shows the "Recorded ... Undo" alert; nobody would see an in-app toast.
        // A normal ingest, or a hand-off while the app is in front, keeps today's in-app toast.
        final away = viaLine && !_inFront() ? _onRecordedAway : null;
        if (cb != null) cb(recorded);
        if (away != null) {
          await _reportAway(away, recorded, payee);
        } else if (cb == null) {
          showQueuedYesToasts([for (final r in recorded) if (!r.automatic) r], undoQueuedYes);
          // 0.2.2 B2d: rows Auto-record wrote (no tap); Undo = the same soft delete, and the person STAYS on
          // Auto-record (D-U, reverses S-3; the ledger hook leaves the rule alone). The message gets the plain
          // payee name (no digits, hard_rule_arrival_toast.dart) and the category's name.
          final auto = [for (final r in recorded) if (r.automatic) r];
          if (auto.isNotEmpty) {
            final labels = autoArrivalLabels(payee, await _categoryNamesOf({for (final r in auto) r.categoryId}));
            showAutoArrivalToasts(auto, undoQueuedYes, nameOf: labels.nameOf, categoryOf: labels.categoryOf);
          }
        }
      }
    } catch (_) {}
    await _refreshCategoryNames();
  }

  /// Tells [away] what [recorded] holds (names and category names for the alert). Never throws; one second at most.
  Future<void> _reportAway(
    Future<void> Function(List<RecordedNotice> notices) away,
    List<QueuedYesRecorded> recorded,
    Map<String, String?> payee,
  ) async {
    try {
      final names = await _categoryNamesOf({for (final r in recorded) r.categoryId});
      await away([
        for (final r in recorded)
          RecordedNotice(
            itemId: r.itemId,
            rowId: r.rowId,
            amountCents: r.amountCents,
            automatic: r.automatic,
            name: payee[r.itemId],
            category: names[r.categoryId],
          ),
      ]).timeout(const Duration(seconds: 1));
    } catch (_) {}
  }

  /// Category id -> name for [ids] (empty when they cannot be read; the message then shows its placeholder).
  Future<Map<int, String>> _categoryNamesOf(Set<int> ids) async {
    try {
      final rows = await (await _database())
          .rawQuery('SELECT id, name FROM classifications WHERE id IN (${List.filled(ids.length, '?').join(',')})', [...ids]);
      return {for (final r in rows) if (r['id'] is int && r['name'] is String) r['id'] as int: r['name'] as String};
    } catch (_) {
      return const {};
    }
  }

  Future<bool> _categoryActive(int id) async => (await (await _database())
          .rawQuery('SELECT 1 FROM classifications WHERE id = ? AND active = 1', [id]))
      .isNotEmpty;

  /// 0.2.3 W3: the same refresh, queued with the imports, for Manage categories to call right after an add,
  /// rename, delete or restore (main.dart sets it as `CategoryEditHook.hook`). Never throws.
  Future<void> refreshCategoryNames() => _locked(_refreshCategoryNames);

  /// Keeps the Kotlin alert's category names current (written only when they changed). 0.2.3 F1b: ALWAYS written
  /// (not only while an Ask first rule exists): the suggestion button after a Parse tap shows a category name, and
  /// the background parse reads the active categories from these names.
  Future<void> _refreshCategoryNames() async {
    try {
      final rows = await (await _database()).rawQuery('SELECT id, name FROM classifications WHERE active = 1');
      final names = {for (final r in rows) if (r['id'] is int && r['name'] is String) r['id'] as int: r['name'] as String};
      if (names.length == _namesWritten.length && names.entries.every((e) => _namesWritten[e.key] == e.value)) return;
      await CategoryNameCache().write(names);
      _namesWritten = names;
    } catch (_) {}
  }

  /// Undo of one entry recorded from a queued Yes: Recently deleted (restorable for 1 hour). A row already
  /// deleted or gone is left alone.
  Future<void> undoQueuedYes(QueuedYesRecorded e) => _locked(() async {
        final db = await _database();
        final row = (await db.query('transactions', columns: ['deleted_at'], where: 'id = ?', whereArgs: [e.rowId]))
            .firstOrNull;
        if (row != null && row['deleted_at'] == null) {
          await TransactionDao.softDelete(db, id: e.rowId);
          _onSaved();
        }
        await _reloadTrail();
      });

  /// Marks the row "Recorded automatically" (0.2.1 on; older rows stay unmarked). The database only
  /// allows it on a non-Cash row from an SMS parse; a refusal leaves the row recorded, unmarked.
  Future<void> _markAutomatic(int rowId) async {
    try {
      await TransactionDao.markRecordedAutomatically(await _database(), id: rowId);
    } catch (_) {}
  }

  /// The switch for airtime for another number (default OFF); same behaviour.
  Future<void> setAirtimeAutoOther(bool on) => _locked(() async {
        await _writeAirtimeAutoOther(on);
        airtime.setOnOther(on);
        await _autoRecordPending();
        await _publish();
      });

  /// The switch: remembers the choice; turning it ON records the Airtime items
  /// that already wait (same type the user just agreed to).
  Future<void> setAirtimeAuto(bool on) => _locked(() async {
        await _writeAirtimeAuto(on);
        airtime.setOn(on);
        await _autoRecordPending();
        await _publish();
      });

  /// Shows the stored trail: [entries] (just written) or a fresh read, joined
  /// to the ledger. A failure leaves the list as it was.
  Future<void> _reloadTrail([List<TrailEntry>? entries]) async {
    try {
      airtime.setTrail(await joinTrail(await _database(), entries ?? await _trailStore.load()));
    } catch (_) {}
  }

  /// Undo of one auto-recorded entry: it moves to Recently deleted (the
  /// existing soft delete, restorable for 1 hour) and leaves every total.
  /// The row is read first: one already in Recently deleted, or gone, is left
  /// alone (a second Undo must not move its 1 hour window).
  Future<void> undoAutoRecord(AutoRecorded e) => _locked(() async {
        final db = await _database();
        final row = (await db.query('transactions', columns: ['deleted_at'], where: 'id = ?', whereArgs: [e.rowId]))
            .firstOrNull;
        if (row != null && row['deleted_at'] == null) {
          await TransactionDao.softDelete(db, id: e.rowId);
          _onSaved();
        }
        await _reloadTrail();
      });

}

Future<bool> _prefsReadAirtimeAuto() async =>
    (await SharedPreferences.getInstance()).getBool(kAirtimeAutoPrefKey) ?? false;

Future<void> _prefsWriteAirtimeAuto(bool on) async =>
    (await SharedPreferences.getInstance()).setBool(kAirtimeAutoPrefKey, on);

Future<bool> _prefsReadAirtimeAutoOther() async =>
    (await SharedPreferences.getInstance()).getBool(kAirtimeAutoOtherPrefKey) ?? false;

Future<void> _prefsWriteAirtimeAutoOther(bool on) async =>
    (await SharedPreferences.getInstance()).setBool(kAirtimeAutoOtherPrefKey, on);

/// One airtime row the shared line wrote (see [RealWaitingAutoRecord._tellAirtimeAway]).
class _AirtimeWritten {
  const _AirtimeWritten(this.itemId, this.rowId, this.amountCents, this.other, this.categoryId);
  final String itemId;
  final int rowId;
  final int amountCents;
  final bool other;
  final int categoryId;
}
