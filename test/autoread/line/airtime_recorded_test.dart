@Tags(['autoread'])
library;

// 0.2.3 H3 (a): the airtime Recorded alert. A parsed airtime item that waits is recorded by the shared line's import
// (`importQueuedNow`, the same `_autoRecordPending` an ingest runs). What the app tells Kotlin about those rows:
//  - told ONCE per entry, only while the app is NOT in front (in front: the in-app pill; the stale "queued" line is cleared);
//  - never for a normal ingest; never while paused or with the switch off; a failed tell never undoes the write;
//  - the alert has no name; its text is the kind; Undo is the repository's own soft delete (once, twice, missing row).
// Real in-memory database, invented messages only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/bridge/fake_autoread_bridge.dart';
import 'package:mmogo/autoread/data/airtime_trail_store.dart';
import 'package:mmogo/autoread/data/queued_yes.dart';
import 'package:mmogo/autoread/data/real_waiting_repository.dart';
import 'package:mmogo/autoread/line/line_channel.dart';
import 'package:mmogo/autoread/line/recorded_notice.dart';
import 'package:mmogo/autoread/service/autoread_service.dart';
import 'package:mmogo/data/db/schema.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../domain/parsing/sample_messages.dart';
import '../../support/fake_trail_prefs.dart';
import '../../support/pending_store_stand_in.dart';
import '../../support/waiting_fakes.dart' show heldIdFor;

final _t0 = DateTime(2026, 12, 2, 14, 5);

void main() {
  late Database db;
  late FakeAutoReadBridge bridge;
  late RealWaitingRepository repo;
  late List<RecordedNotice> told;
  late List<QueuedYesRecorded> followUps;
  var mine = false;
  var other = false;
  var paused = false;
  var inFront = false;
  var failTell = false;

  setUp(() async {
    mine = false;
    other = false;
    paused = false;
    inFront = false;
    failTell = false;
    told = [];
    followUps = [];
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
            version: 5,
            singleInstance: false,
            onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
            onCreate: (d, v) async {
              await AppSchema.createSchema(d);
              await AppSchema.seed(d);
            }));
    bridge = FakeAutoReadBridge(now: () => _t0);
    final store = InMemoryPendingStore();
    repo = RealWaitingRepository(
      bridge: bridge,
      store: store,
      service: AutoReadService(bridge: bridge, store: store, savedCodes: TransactionCodeLookup(() async => db), now: () => _t0),
      database: () async => db,
      now: () => _t0,
      captureIdentity: () async => true,
      timer: (after, fire) => Timer(const Duration(days: 365), () {}),
      readAirtimeAuto: () async => mine,
      writeAirtimeAuto: (_) async {},
      readAirtimeAutoOther: () async => other,
      writeAirtimeAutoOther: (_) async {},
      readPaused: () async => paused,
      trailStore: AirtimeTrailStore(prefs: FakeTrailPrefs(), now: () => _t0),
      queuedYes: false, // no Yes marks here: only the airtime step of the line import is under test
      onQueuedYes: followUps.addAll,
      inFront: () => inFront,
      onRecordedAway: (n) async {
        if (failTell) throw StateError('no channel');
        told.addAll(n);
      },
    );
  });
  tearDown(() async {
    repo.dispose();
    await db.close();
  });

  Future<List<Map<String, Object?>>> live() => db.query('transactions', where: 'deleted_at IS NULL');

  /// A parsed airtime item that waits (both switches off while it is parsed).
  Future<void> waiting(int n, String sms) async {
    bridge.hold(heldIdFor(n), sms, _t0.subtract(const Duration(minutes: 5)));
    await repo.ingest();
    expect(await repo.parse(heldIdFor(n)), ParseOutcome.parsed);
    expect(await live(), isEmpty);
  }

  test('app not in front: the line import records the airtime and tells Kotlin once (no name, kind as the category)', () async {
    await waiting(1, kSampleAirtime);
    mine = true;
    expect(await repo.importQueuedNow(), kLineDone);
    final rows = await live();
    expect(rows.single['source_type'], 'AIRTIME');
    expect(rows.single['recorded_automatically'], 1);
    expect(told, hasLength(1));
    expect(told.single.itemId, heldIdFor(1));
    expect(told.single.rowId, rows.single['id']);
    expect(told.single.amountCents, 20000);
    expect(told.single.automatic, isTrue);
    expect(told.single.name, isNull);
    expect(told.single.category, 'For myself');
    expect(told.single.toMap().keys.toSet(), {'id', 'rowId', 'cents', 'auto', 'name', 'category'});
    expect(followUps.single.rowId, rows.single['id']); // the headless writer's ledger follow-up list
    expect(await repo.importQueuedNow(), kLineDone); // a repeat: the item is gone, nothing is told again
    expect(told, hasLength(1));
    expect(await live(), hasLength(1));
  });

  test('For another number tells the other kind', () async {
    await waiting(1, kSampleAirtimeOtherReal);
    other = true;
    await repo.importQueuedNow();
    expect(told.single.category, 'For another number');
    expect(told.single.name, isNull);
  });

  test('app in front: recorded, NOTHING told, the stale queued line is cleared', () async {
    await waiting(1, kSampleAirtime);
    mine = true;
    inFront = true;
    await repo.importQueuedNow();
    expect(await live(), hasLength(1));
    expect(told, isEmpty);
    expect(followUps, isEmpty);
    expect(bridge.cancelledAlerts, contains(heldIdFor(1)));
  });

  test('a normal ingest records airtime and tells nothing (the in-app pill is the notice)', () async {
    await waiting(1, kSampleAirtime);
    mine = true;
    await repo.ingest();
    expect(await live(), hasLength(1));
    expect(told, isEmpty);
  });

  test('switch off or paused: the line import records no airtime and tells nothing', () async {
    await waiting(1, kSampleAirtime);
    await repo.importQueuedNow(); // both off
    expect(await live(), isEmpty);
    mine = true;
    paused = true;
    await repo.importQueuedNow();
    expect(await live(), isEmpty);
    expect(told, isEmpty);
    paused = false;
    await repo.importQueuedNow();
    expect(await live(), hasLength(1));
    expect(told, hasLength(1));
  });

  test('a pause that cannot be read counts as paused for the line import too', () async {
    await waiting(1, kSampleAirtime);
    final other2 = InMemoryPendingStore();
    final repo2 = RealWaitingRepository(
      bridge: bridge,
      store: other2,
      service: AutoReadService(bridge: bridge, store: other2, savedCodes: TransactionCodeLookup(() async => db), now: () => _t0),
      database: () async => db,
      now: () => _t0,
      readAirtimeAuto: () async => true,
      readPaused: () async => throw StateError('prefs'),
      queuedYes: false,
      trailStore: AirtimeTrailStore(prefs: FakeTrailPrefs(), now: () => _t0),
    );
    addTearDown(repo2.dispose);
    await repo2.importQueuedNow();
    expect(await live(), isEmpty);
  });

  test('a failed tell never undoes the write', () async {
    await waiting(1, kSampleAirtime);
    mine = true;
    failTell = true;
    expect(await repo.importQueuedNow(), kLineDone);
    expect(await live(), hasLength(1));
    expect(told, isEmpty);
  });

  test('Undo of an airtime row: once = done (Recently deleted), twice = gone, a missing row = gone', () async {
    await waiting(1, kSampleAirtime);
    mine = true;
    await repo.importQueuedNow();
    final id = told.single.rowId;
    expect(await repo.undoRowNow(id), kLineDone);
    expect(await live(), isEmpty);
    Future<Object?> deletedAt() async =>
        (await db.query('transactions', columns: ['deleted_at'], where: 'id = ?', whereArgs: [id])).single['deleted_at'];
    final first = await deletedAt();
    expect(first, isNotNull); // soft delete: restorable from Recently deleted
    expect(await repo.undoRowNow(id), kLineGone);
    expect(await deletedAt(), first); // the 1 h window did not move
    expect(await repo.undoRowNow(99999), kLineGone);
  });
}
