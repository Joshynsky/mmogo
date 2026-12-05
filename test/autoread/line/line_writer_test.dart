@Tags(['autoread'])
library;

// 0.2.3 H1 (the shared line), the headless WRITER's job (runLineWrite) on a real temp database FILE with the live schema:
//  - it records the queued entry through the app's own import, runs the rule steps before closing, closes, and only THEN
//    tells Kotlin "closed" (the lock goes back after the file is closed);
//  - it never creates, upgrades or opens a database it should not: a missing file, an old version, a file that is not
//    ours, a hung open all leave the mark queued and the file as it was;
//  - "closed" is not claimed when the close is not confirmed (Kotlin's watchdog then decides).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/bridge/fake_autoread_bridge.dart';
import 'package:mmogo/autoread/data/pending_items_store.dart';
import 'package:mmogo/autoread/data/queued_yes.dart';
import 'package:mmogo/autoread/data/real_waiting_repository.dart';
import 'package:mmogo/autoread/line/line_channel.dart';
import 'package:mmogo/autoread/line/line_writer.dart';
import 'package:mmogo/autoread/model/rule_hint.dart';
import 'package:mmogo/autoread/model/waiting_item.dart';
import 'package:mmogo/autoread/rules/fake_undone_codes.dart';
import 'package:mmogo/autoread/rules/rule_model.dart';
import 'package:mmogo/autoread/service/autoread_service.dart';
import 'package:mmogo/data/db/db_open.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/waiting_fakes.dart';

final _t0 = DateTime(2026, 12, 2, 14, 5);

class _Store implements PendingItemsStore {
  final List<WaitingItem> items = [];
  @override
  Future<StoreResult> put(WaitingItem item, {required int generation}) async {
    items.add(item);
    return StoreResult.stored;
  }

  @override
  Future<List<WaitingItem>> list() async => List.of(items);
  @override
  Future<void> remove(String id) async => items.removeWhere((i) => i.id == id);
  @override
  Future<int> readGeneration() async => 1;
  @override
  Future<int> bumpGeneration() async => 2;
  @override
  Future<bool> containsCode(String displayCode) async => items.any((i) => i.parsed?.code == displayCode);
  @override
  Future<int> count() async => items.length;
}

class _Marks implements YesMarks {
  final Map<String, DateTime> marks = {};
  @override
  Future<Map<String, DateTime>> read() async => Map.of(marks);
  @override
  Future<void> remove(Iterable<String> ids) async => ids.forEach(marks.remove);
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late String path;
  late _Store store;
  late _Marks marks;
  late List<String> events;
  late int cat;

  Future<Database> openLive() =>
      openMmogoDatabase(databaseFactoryFfi, path, singleInstance: false, onCreate: refuseCreate, onUpgrade: refuseUpgrade);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('line_writer_');
    path = '${dir.path}${Platform.pathSeparator}mmogo.db';
    // A live-schema file, created the way the app creates it (migrations to the current version).
    final fresh = await openMmogoDatabase(databaseFactoryFfi, path, singleInstance: false);
    cat = (await fresh.rawQuery('SELECT id FROM classifications WHERE active = 1 ORDER BY id LIMIT 1')).first['id']! as int;
    await fresh.close();
    store = _Store();
    marks = _Marks();
    events = [];
  });
  tearDown(() async {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> addAsk(int n) async {
    final item = WaitingItem(
      id: heldIdFor(n),
      kind: WaitingKind.waitingCategory,
      heldAt: _t0.subtract(const Duration(minutes: 20)),
      parsed: sampleFields(n, _t0),
      hint: RuleHint(level: RuleLevel.askFirst, type: ReceiverType.sendMoney, key: '0700000000', suggested: [cat]),
    );
    await store.put(item, generation: 1);
    marks.marks[item.id] = _t0.subtract(const Duration(minutes: 1));
  }

  LineWriteDeps deps({
    Future<Database?> Function()? open,
    Duration cap = const Duration(seconds: 5),
    List<QueuedYesRecorded>? seen,
    bool undoSteps = false,
  }) =>
      LineWriteDeps(
        open: () async {
          final db = await (open ?? openLive)();
          events.add(db == null ? 'open:none' : 'open');
          return db;
        },
        buildRepository: (db, recorded) {
          final bridge = FakeAutoReadBridge(now: () => _t0);
          return RealWaitingRepository(
            bridge: bridge,
            store: store,
            service: AutoReadService(bridge: bridge, store: store, savedCodes: TransactionCodeLookup(() async => db), now: () => _t0),
            database: () async => db,
            now: () => _t0,
            captureIdentity: () async => true,
            timer: (after, fire) => Timer(const Duration(days: 365), () {}),
            readAirtimeAuto: () async => false,
            writeAirtimeAuto: (_) async {},
            readAirtimeAutoOther: () async => false,
            writeAirtimeAutoOther: (_) async {},
            yesMarks: marks,
            undoneCodes: FakeUndoneCodes(),
            onQueuedYes: recorded.addAll,
            inFront: () => false,
          );
        },
        afterRecorded: (db, recorded) async {
          // The file is still open here: the rule steps read the row.
          final rows = await db.query('transactions', where: 'id = ?', whereArgs: [recorded.first.rowId]);
          events.add('after:${rows.length}');
          seen?.addAll(recorded);
        },
        reportClosed: () async => events.add('closed'),
        afterUndone: undoSteps ? (db, rowId) async => events.add('afterUndone:$rowId') : null,
        reportUndone: undoSteps ? (result) async => events.add('undone:$result') : null,
        cap: cap,
        closeTimeout: const Duration(milliseconds: 500),
      );

  Future<List<Map<String, Object?>>> rowsOnDisk() async {
    final db = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    try {
      return await db.query('transactions');
    } finally {
      await db.close();
    }
  }

  test('writes the queued entry, runs the rule steps while the file is open, then reports closed LAST', () async {
    await addAsk(1);
    final seen = <QueuedYesRecorded>[];
    final out = await runLineWrite(heldIdFor(1), deps(seen: seen));
    expect(out, LineWriteOutcome.written);
    expect(events, ['open', 'after:1', 'closed']);
    final rows = await rowsOnDisk();
    expect(rows, hasLength(1));
    expect(rows.single['classification_id'], cat);
    expect(seen.single.rowId, rows.single['id']);
    expect(marks.marks, isEmpty);
    expect(store.items, isEmpty);
  });

  test('a second run for the same entry writes nothing more (duplicate safety across a hand-off and a drain)', () async {
    await addAsk(1);
    await runLineWrite(heldIdFor(1), deps());
    marks.marks[heldIdFor(1)] = _t0.subtract(const Duration(seconds: 10)); // a queued copy comes back
    events.clear();
    final out = await runLineWrite(heldIdFor(1), deps());
    expect(out, LineWriteOutcome.nothing);
    expect(await rowsOnDisk(), hasLength(1));
    expect(events.last, 'closed');
  });

  test('no database file: nothing is created, nothing written, closed is reported (no handle was opened)', () async {
    File(path).deleteSync();
    await addAsk(1);
    final out = await runLineWrite(heldIdFor(1), deps(open: () async => null));
    expect(out, LineWriteOutcome.skipped);
    expect(File(path).existsSync(), isFalse);
    expect(marks.marks, hasLength(1)); // still queued
    expect(events, ['open:none', 'closed']);
  });

  test('a database at an older version is refused (never upgraded), the mark stays, the file is as it was', () async {
    final raw = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(singleInstance: false));
    await raw.execute('PRAGMA user_version = 3');
    await raw.close();
    final before = File(path).readAsBytesSync();
    await addAsk(1);
    final out = await runLineWrite(heldIdFor(1), deps());
    expect(out, LineWriteOutcome.failed);
    expect(marks.marks, hasLength(1));
    final raw2 = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(singleInstance: false));
    expect((await raw2.rawQuery('PRAGMA user_version')).single.values.single, 3);
    await raw2.close();
    expect(File(path).readAsBytesSync().length, before.length);
    expect(events.last, 'closed'); // the refused open left no handle
  });

  test('an empty file (version 0) is refused, never created into a database', () async {
    File(path).writeAsBytesSync(const []);
    await addAsk(1);
    final out = await runLineWrite(heldIdFor(1), deps());
    expect(out, LineWriteOutcome.failed);
    expect(marks.marks, hasLength(1));
    final raw = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(singleInstance: false));
    expect((await raw.rawQuery("SELECT COUNT(*) FROM sqlite_master WHERE type='table'")).single.values.single, 0);
    await raw.close();
  });

  test('a hung open ends at the cap, writes nothing, and does NOT claim closed (Kotlin watchdog decides)', () async {
    await addAsk(1);
    final c = Completer<Database?>();
    final out = await runLineWrite(heldIdFor(1), deps(open: () => c.future, cap: const Duration(milliseconds: 100)));
    expect(out, LineWriteOutcome.failed);
    expect(events, isNot(contains('closed')));
    expect(marks.marks, hasLength(1));
    // The open finishes later: whatever it opened is closed by the writer, not leaked.
    final late = await openLive();
    c.complete(late);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(late.isOpen, isFalse);
  });

  test('a hung import ends at the cap, the file is still closed and closed is reported', () async {
    await addAsk(1);
    final out = await runLineWrite(
      heldIdFor(1),
      LineWriteDeps(
        open: openLive,
        buildRepository: (db, recorded) {
          final bridge = FakeAutoReadBridge(now: () => _t0);
          return RealWaitingRepository(
            bridge: bridge,
            store: store,
            service: AutoReadService(bridge: bridge, store: store, savedCodes: TransactionCodeLookup(() async => db), now: () => _t0),
            database: () => Completer<Database>().future, // never answers
            now: () => _t0,
            timer: (after, fire) => Timer(const Duration(days: 365), () {}),
            readAirtimeAuto: () async => false,
            writeAirtimeAuto: (_) async {},
            readAirtimeAutoOther: () async => false,
            writeAirtimeAutoOther: (_) async {},
            yesMarks: marks,
            undoneCodes: FakeUndoneCodes(),
            inFront: () => false,
          );
        },
        afterRecorded: (_, _) async {},
        reportClosed: () async => events.add('closed'),
        cap: const Duration(milliseconds: 300),
        closeTimeout: const Duration(milliseconds: 500),
      ),
    );
    expect(out, LineWriteOutcome.failed);
    expect(events, ['closed']);
    expect(await rowsOnDisk(), isEmpty);
    expect(marks.marks, hasLength(1));
  });

  test('a bad id never opens anything', () async {
    final out = await runLineWrite('not-an-id', deps());
    expect(out, LineWriteOutcome.skipped);
    expect(events, ['closed']);
  });

  test('an entry whose code is already recorded writes no second row (the code index and the pre-check)', () async {
    await addAsk(1);
    // The code index refuses the row: a row with this code already exists as a non-deleted, non-cash row.
    final pre = await openLive();
    final item = store.items.single;
    await pre.insert('transactions', {
      'display_code': item.parsed!.code,
      'source_type': 'SEND_MONEY',
      'amount_cents': 1,
      'transaction_cost_cents': 0,
      'classification_id': cat,
      'raw_parse_source': 'SMS_PARSE',
      'transaction_occurred_at': 1,
      'created_at': 1,
    });
    await pre.close();
    final out = await runLineWrite(heldIdFor(1), deps());
    expect(out, LineWriteOutcome.nothing); // already recorded: nothing new, no second row
    expect(await rowsOnDisk(), hasLength(1));
    expect(marks.marks, isEmpty);
  });

  // ---------------------------------------------------------------- 0.2.3 H2: the headless Undo
  Future<int> writeOne() async {
    await addAsk(1);
    await runLineWrite(heldIdFor(1), deps());
    events.clear();
    return (await rowsOnDisk()).single['id']! as int;
  }

  test('H2 undo: the row goes to Recently deleted, the ledger step runs while the file is open, closed then the result', () async {
    final row = await writeOne();
    final out = await runLineUndo(heldIdFor(1), row, deps(undoSteps: true));
    expect(out, kLineDone);
    expect(events, ['open', 'afterUndone:$row', 'closed', 'undone:done']);
    final rows = await rowsOnDisk();
    expect(rows, hasLength(1)); // soft delete: the row is still there
    expect(rows.single['deleted_at'], isNotNull);
  });

  test('H2 undo twice: the second finds it already removed, changes nothing (the 1 hour window does not move)', () async {
    final row = await writeOne();
    await runLineUndo(heldIdFor(1), row, deps(undoSteps: true));
    final stamp = (await rowsOnDisk()).single['deleted_at'];
    events.clear();
    final out = await runLineUndo(heldIdFor(1), row, deps(undoSteps: true));
    expect(out, kLineGone);
    expect(events, ['open', 'closed', 'undone:gone']); // no ledger step: nothing changed
    expect((await rowsOnDisk()).single['deleted_at'], stamp);
  });

  test('H2 undo of a row that does not exist: gone, nothing else touched', () async {
    final row = await writeOne();
    final out = await runLineUndo(heldIdFor(1), row + 100, deps(undoSteps: true));
    expect(out, kLineGone);
    expect((await rowsOnDisk()).single['deleted_at'], isNull); // the real row is untouched
  });

  test('H2 undo touches only that row', () async {
    await addAsk(1);
    await addAsk(5);
    await runLineWrite(heldIdFor(1), deps());
    await runLineWrite(heldIdFor(5), deps());
    final rows = await rowsOnDisk();
    expect(rows, hasLength(2));
    final first = rows.first['id']! as int;
    await runLineUndo(heldIdFor(1), first, deps(undoSteps: true));
    final after = await rowsOnDisk();
    expect(after.where((r) => r['id'] == first).single['deleted_at'], isNotNull);
    expect(after.where((r) => r['id'] != first).single['deleted_at'], isNull);
  });

  test('H2 undo with no file, an old version or a bad id: nothing is claimed (no result is reported), nothing changes', () async {
    final row = await writeOne();
    expect(await runLineUndo('not-an-id', row, deps(undoSteps: true)), isNull);
    expect(events, ['closed']);
    events.clear();
    expect(await runLineUndo(heldIdFor(1), row, deps(undoSteps: true, open: () async => null)), isNull);
    expect(events, ['open:none', 'closed']);
    final raw = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(singleInstance: false));
    await raw.execute('PRAGMA user_version = 3');
    await raw.close();
    events.clear();
    expect(await runLineUndo(heldIdFor(1), row, deps(undoSteps: true)), isNull);
    expect(events, ['closed']); // refused open, handle closed, no 'undone'
    expect(events.where((e) => e.startsWith('undone')), isEmpty);
  });

  test('H2 undo that hangs ends at the cap: file closed, no result claimed', () async {
    final row = await writeOne();
    final out = await runLineUndo(
      heldIdFor(1),
      row,
      LineWriteDeps(
        open: openLive,
        buildRepository: (db, recorded) {
          final bridge = FakeAutoReadBridge(now: () => _t0);
          return RealWaitingRepository(
            bridge: bridge,
            store: store,
            service: AutoReadService(bridge: bridge, store: store, savedCodes: TransactionCodeLookup(() async => db), now: () => _t0),
            database: () => Completer<Database>().future, // never answers
            now: () => _t0,
            timer: (after, fire) => Timer(const Duration(days: 365), () {}),
            readAirtimeAuto: () async => false,
            writeAirtimeAuto: (_) async {},
            readAirtimeAutoOther: () async => false,
            writeAirtimeAutoOther: (_) async {},
            yesMarks: marks,
            undoneCodes: FakeUndoneCodes(),
            inFront: () => false,
          );
        },
        afterRecorded: (_, _) async {},
        reportClosed: () async => events.add('closed'),
        reportUndone: (r) async => events.add('undone:$r'),
        cap: const Duration(milliseconds: 300),
        closeTimeout: const Duration(milliseconds: 500),
      ),
    );
    expect(out, isNull);
    expect(events, ['closed']);
    expect((await rowsOnDisk()).single['deleted_at'], isNull);
  });
}
