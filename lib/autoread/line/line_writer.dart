/// §AUTOREAD.LINE.WRITER - 0.2.3 H1 ("one shared line"): the headless WRITER. Autoread build only.
///
/// Kotlin's SharedLine starts it ONLY when no app engine exists in the process and no other background job holds the
/// database ([LineGate] decision WRITE_ALONE); the lock is already held when this runs. It runs the app's OWN queued import
/// ([RealWaitingRepository.importQueuedNow]: the same checks, the same save, the same ledger steps as a resume ingest) against
/// a database it opens itself through Android's SQLite (the sqflite plugin, the same library the app uses), then closes it
/// and tells Kotlin ("closed") BEFORE it says "done". Kotlin gives the lock back when it hears "closed".
///
/// Conservative by construction (any doubt = nothing written, the mark stays queued):
///  - the file must exist, and must be at the current schema: the open refuses to create, upgrade or downgrade
///    ([refuseCreate] / [refuseUpgrade]), so a missing, empty, old or newer database is left alone;
///  - the whole job is capped ([kLineWriterCapMs]); Kotlin's watchdog is longer, so Dart normally ends first;
///  - "closed" is reported only when the handle really closed; if it did not, Kotlin's watchdog decides (see LineGate.timeoutAction);
///  - a row's mark is removed only after the row is committed (queued_yes.dart), so a crash or kill leaves the entry queued;
///  - the rule counters and the history summary that the app updates through its ledger hooks are run here, awaited,
///    before the file is closed ([LineWriteDeps.afterRecorded]).
/// No message text is read here beyond what the repository already stores; nothing is logged.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db/db_open.dart';
import '../background/parse_entry.dart' show BackgroundBridge, NoSavedCodes, readRecordReceiverDetails;
import '../data/airtime_trail_store.dart';
import '../data/ledger_rule_events.dart';
import '../data/pending_items_store.dart';
import '../data/queued_yes.dart' show QueuedYesRecorded;
import '../data/real_waiting_repository.dart';
import '../history/history_summary_writer.dart';
import '../model/waiting_item.dart' show isValidHeldId;
import '../rules/prefs_hard_rule_pause.dart' show PrefsHardRulePause;
import '../rules/prefs_rule_engine.dart';
import '../rules/prefs_rule_store.dart';
import '../rules/prefs_undone_codes.dart';
import '../rules/receiver_key.dart' show isPochiPerson;
import '../service/autoread_service.dart';
import 'line_channel.dart';

/// Thrown by the refusing open callbacks (a mmogo database is never created or upgraded by a background job).
class LineRefusedOpen extends StateError {
  LineRefusedOpen(super.message);
}

Never refuseCreate(Database db, int version) => throw LineRefusedOpen('The database does not exist yet.');

Never refuseUpgrade(Database db, int oldVersion, int newVersion) =>
    throw LineRefusedOpen('The database is not at the current version.');

/// `<databases dir>/mmogo.db` through the plugin factory; null when the file does not exist (never created here).
Future<String?> lineDatabasePath() async {
  final dir = await databaseFactory.getDatabasesPath();
  final path = '$dir${Platform.pathSeparator}mmogo.db';
  return File(path).existsSync() ? path : null;
}

/// Opens the live database for the writer: Android's SQLite, its own connection ([singleInstance] false), refusing to
/// create, upgrade or downgrade. Null when there is nothing safe to open.
Future<Database?> openLineDatabase() async {
  DartPluginRegistrant.ensureInitialized();
  final path = await lineDatabasePath();
  if (path == null) return null;
  return openMmogoDatabase(
    databaseFactory,
    path,
    singleInstance: false,
    onCreate: refuseCreate,
    onUpgrade: refuseUpgrade,
  );
}

/// What the writer needs, so a test can run the whole job against a temp database.
class LineWriteDeps {
  LineWriteDeps({
    required this.open,
    required this.buildRepository,
    required this.afterRecorded,
    required this.reportClosed,
    this.cap = const Duration(milliseconds: kLineWriterCapMs),
    this.closeTimeout = const Duration(seconds: 2),
    this.afterUndone,
    this.reportUndone,
  });

  /// Null = no safe database: nothing is written.
  final Future<Database?> Function() open;

  /// A repository over [db] that imports only the queued marks. [recorded] collects what was written.
  final RealWaitingRepository Function(Database db, List<QueuedYesRecorded> recorded) buildRepository;

  /// Runs the rule counters and the history summary for each written row, BEFORE the file is closed.
  final Future<void> Function(Database db, List<QueuedYesRecorded> recorded) afterRecorded;

  /// Tells Kotlin the handle is closed (the lock goes back). Called once, only when the handle really closed or never opened.
  final Future<void> Function() reportClosed;

  /// H2: runs the ledger follow-up of an Undo (undone code, history summary) for [rowId], BEFORE the file is closed.
  final Future<void> Function(Database db, int rowId)? afterUndone;

  /// H2: tells Kotlin the Undo's result ("done" | "gone") after the handle is closed.
  final Future<void> Function(String result)? reportUndone;

  final Duration cap;
  final Duration closeTimeout;
}

/// The outcome of one writer run, for the tests and for the optional words-only log.
enum LineWriteOutcome { written, nothing, skipped, failed }

/// Runs the writer for the entry [id]. Never throws.
Future<LineWriteOutcome> runLineWrite(String id, LineWriteDeps deps) async {
  final recorded = <QueuedYesRecorded>[];
  return _runOnLine<LineWriteOutcome>(
    id,
    deps,
    recorded: recorded,
    skipped: LineWriteOutcome.skipped,
    failed: LineWriteOutcome.failed,
    work: (db, repo, left) async {
      await repo.importQueuedNow().timeout(left);
      if (recorded.isNotEmpty) {
        await deps.afterRecorded(db, recorded).timeout(const Duration(seconds: 2), onTimeout: () {});
      }
      return recorded.isEmpty ? LineWriteOutcome.nothing : LineWriteOutcome.written;
    },
  );
}

/// 0.2.3 H2: the headless UNDO of one row ([rowId], the row a background write recorded), for the Undo button of the
/// Recorded alert when no app engine exists in the process. The SAME open / refusal / cap / close rules as
/// [runLineWrite]; the work is the repository's own [RealWaitingRepository.undoRowNow] (the in-app Undo's soft delete), then the
/// ledger follow-up the app's hooks would have run ([LineWriteDeps.afterUndone]: the undone code and the history
/// summary), all before the file is closed. Reports "done" / "gone" to Kotlin AFTER the close; nothing is reported when
/// nothing is known (a refused open, an error, a timeout): Kotlin then says "open mmogo to remove it". Never throws.
Future<String?> runLineUndo(String id, int rowId, LineWriteDeps deps) async {
  String? answer;
  final r = await _runOnLine<String?>(
    id,
    deps,
    recorded: null,
    skipped: null,
    failed: null,
    work: (db, repo, left) async {
      final word = await repo.undoRowNow(rowId).timeout(left);
      if (word == kLineDone) {
        await deps.afterUndone?.call(db, rowId).timeout(const Duration(seconds: 2), onTimeout: () {});
      }
      answer = word;
      return word;
    },
  );
  final result = r ?? answer;
  if (result == kLineDone || result == kLineGone) {
    await _safe(() => deps.reportUndone?.call(result!) ?? Future<void>.value());
    return result;
  }
  return null;
}

/// The shared skeleton of every headless job: open (refusing to create or upgrade), run [work] inside the cap, close, tell
/// Kotlin "closed" only when the handle really closed. [recorded] is what the repository collects for a write job.
Future<R> _runOnLine<R>(
  String id,
  LineWriteDeps deps, {
  required List<QueuedYesRecorded>? recorded,
  required R skipped,
  required R failed,
  required Future<R> Function(Database db, RealWaitingRepository repo, Duration left) work,
}) async {
  if (!isValidHeldId(id)) {
    await _safe(deps.reportClosed); // nothing was opened
    return skipped;
  }
  final started = Stopwatch()..start();
  Database? db;
  RealWaitingRepository? repo;
  var outcome = failed;
  var openTimedOut = false;
  try {
    final opening = deps.open();
    try {
      db = await opening.timeout(deps.cap);
    } on TimeoutException {
      // The open may still finish later: whatever it opens is closed then. Nothing is written, and the close is not
      // confirmed (Kotlin's watchdog verdict applies).
      openTimedOut = true;
      unawaited(opening.then<void>((d) => d?.close(), onError: (Object _) {}).catchError((Object _) {}));
      rethrow;
    }
    if (db == null) {
      outcome = skipped;
    } else {
      repo = deps.buildRepository(db, recorded ?? <QueuedYesRecorded>[]);
      final left = deps.cap - started.elapsed;
      outcome = await work(db, repo, left.isNegative ? const Duration(milliseconds: 1) : left);
    }
  } catch (_) {
    outcome = failed; // a refused open, a timeout or an error: the mark stays queued / the row stays as it is
  }
  try {
    repo?.dispose();
  } catch (_) {}
  var closed = !openTimedOut;
  final handle = db;
  if (handle != null) {
    try {
      await handle.close().timeout(deps.closeTimeout);
    } catch (_) {
      closed = false; // not confirmed: Kotlin's watchdog verdict applies
    }
  }
  if (closed) await _safe(deps.reportClosed);
  return outcome;
}

Future<void> _safe(Future<void> Function() f) async {
  try {
    await f();
  } catch (_) {}
}

/// The real dependencies, over the writer's own channel.
LineWriteDeps realLineWriteDeps(MethodChannel ch) {
  final store = SharedPrefsPendingItemsStore();
  final bridge = BackgroundBridge(channel: ch, generation: store.readGeneration);
  return LineWriteDeps(
    open: openLineDatabase,
    buildRepository: (db, recorded) => RealWaitingRepository(
      bridge: bridge,
      store: store,
      service: AutoReadService(bridge: bridge, store: store, savedCodes: const NoSavedCodes(), now: DateTime.now),
      database: () async => db,
      trailStore: AirtimeTrailStore(prefs: SharedTrailPrefs(), now: DateTime.now),
      onQueuedYes: recorded.addAll, // no toast: there is no screen here
      inFront: () => false,
      // H3: "Pause all Auto-record" also pauses airtime. WITHOUT this the headless writer would record airtime while paused.
      readPaused: PrefsHardRulePause().isPaused,
      // H2: Kotlin shows the "Recorded ... Undo" alert (one call per row; a failure to tell never undoes the write).
      onRecordedAway: (notices) async {
        for (final n in notices) {
          try {
            await ch.invokeMethod<void>(kLineRecorded, n.toMap());
          } catch (_) {}
        }
      },
    ),
    afterRecorded: (db, recorded) async {
      final events = _ledgerEvents(db);
      for (final r in recorded) {
        await events.inserted(r.rowId);
      }
    },
    afterUndone: (db, rowId) => _ledgerEvents(db).removed(rowId),
    reportUndone: (result) => ch.invokeMethod<void>(kLineUndone, {'result': result}),
    reportClosed: () => ch.invokeMethod<void>('closed'),
  );
}

LedgerRuleEvents _ledgerEvents(Database db) {
  final store = PrefsRuleStore();
  return LedgerRuleEvents(
    engine: PrefsRuleEngine(store),
    store: store,
    undone: PrefsUndoneCodes(),
    summary: HistorySummaryWriter(rows: () async => readHistoryRows(db)),
    database: () async => db,
    detailsOn: readRecordReceiverDetails,
    pochiRemembered: isPochiPerson,
  );
}

/// Called by `lineRecordEntry` in lib/main.dart (Kotlin's LineWriter starts it by name with `[heldId]`).
void lineWriterEntry(List<String> args) {
  const ch = MethodChannel(kLineWriterChannel);
  var sent = false;
  Future<void> done() async {
    if (sent) return;
    sent = true;
    try {
      await ch.invokeMethod<void>('done');
    } catch (_) {}
  }

  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    final id = args.isEmpty ? '' : args.first;
    // H2: `[heldId, 'undo', '<rowId>']` undoes one row; anything else imports the queued entry (H1).
    final undoRow = args.length >= 3 && args[1] == kLineUndoArg ? int.tryParse(args[2]) : null;
    if (undoRow != null && undoRow > 0) {
      await runLineUndo(id, undoRow, realLineWriteDeps(ch));
    } else {
      await runLineWrite(id, realLineWriteDeps(ch));
    }
    await done();
  }, (Object e, StackTrace s) {
    // Only the fact of a failure; the error text could carry data. Kotlin's watchdog handles a missing close.
    unawaited(done());
  });
}
