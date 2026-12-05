@Tags(['autoread'])
library;

// 0.2.3 H1 (the shared line), the app side of the hand-off: RealWaitingRepository.importQueuedNow is the SAME queued
// import an ingest runs, as one step of the repository's own write line. Real in-memory database, invented fields.
//  - hand-off once; the same entry twice = one row; late = nothing written and the mark stays;
//  - a failing write keeps the mark and a retry records it once; a kill after the row, before the mark goes, writes
//    nothing twice; the line runs imports one after the other.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/bridge/fake_autoread_bridge.dart';
import 'package:mmogo/autoread/data/pending_items_store.dart';
import 'package:mmogo/autoread/data/queued_yes.dart';
import 'package:mmogo/autoread/data/real_waiting_repository.dart';
import 'package:mmogo/autoread/line/line_channel.dart';
import 'package:mmogo/autoread/model/rule_hint.dart';
import 'package:mmogo/autoread/model/waiting_item.dart';
import 'package:mmogo/autoread/rules/fake_undone_codes.dart';
import 'package:mmogo/autoread/rules/rule_model.dart';
import 'package:mmogo/autoread/service/autoread_service.dart';
import 'package:mmogo/data/db/schema.dart';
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

/// Marks with an event log and an optional failure of the next remove (a kill between the row and the mark going).
class _Marks implements YesMarks {
  final Map<String, DateTime> marks = {};
  final List<String> log = [];
  bool failNextRemove = false;
  Duration readDelay = Duration.zero;
  @override
  Future<Map<String, DateTime>> read() async {
    log.add('read');
    if (readDelay > Duration.zero) await Future<void>.delayed(readDelay);
    return Map.of(marks);
  }

  @override
  Future<void> remove(Iterable<String> ids) async {
    log.add('remove');
    if (failNextRemove) {
      failNextRemove = false;
      throw StateError('killed');
    }
    ids.forEach(marks.remove);
  }
}

void main() {
  late Database db;
  late _Store store;
  late _Marks marks;
  late RealWaitingRepository repo;
  late List<QueuedYesRecorded> toasted;
  late int cat;
  var failDb = 0; // the next N database() calls throw

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    failDb = 0;
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
            version: 5,
            singleInstance: false,
            onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
            onCreate: (d, v) async {
              await AppSchema.createSchema(d);
              await AppSchema.seed(d);
            }));
    cat = (await db.rawQuery('SELECT id FROM classifications WHERE active = 1 ORDER BY id LIMIT 1')).first['id']! as int;
    store = _Store();
    marks = _Marks();
    toasted = [];
    final bridge = FakeAutoReadBridge(now: () => _t0);
    repo = RealWaitingRepository(
      bridge: bridge,
      store: store,
      service: AutoReadService(bridge: bridge, store: store, savedCodes: TransactionCodeLookup(() async => db), now: () => _t0),
      database: () async {
        if (failDb > 0) {
          failDb--;
          throw StateError('database is locked');
        }
        return db;
      },
      now: () => _t0,
      captureIdentity: () async => true,
      timer: (after, fire) => Timer(const Duration(days: 365), () {}),
      readAirtimeAuto: () async => false,
      writeAirtimeAuto: (_) async {},
      readAirtimeAutoOther: () async => false,
      writeAirtimeAutoOther: (_) async {},
      yesMarks: marks,
      undoneCodes: FakeUndoneCodes(),
      onQueuedYes: toasted.addAll,
    );
  });
  tearDown(() async {
    repo.dispose();
    await db.close();
  });

  Future<WaitingItem> addAsk(int n) async {
    final item = WaitingItem(
      id: heldIdFor(n),
      kind: WaitingKind.waitingCategory,
      heldAt: _t0.subtract(const Duration(minutes: 20)),
      parsed: sampleFields(n, _t0),
      hint: RuleHint(level: RuleLevel.askFirst, type: ReceiverType.sendMoney, key: '0700000000', suggested: [cat]),
    );
    await store.put(item, generation: 1);
    marks.marks[item.id] = _t0.subtract(const Duration(minutes: 1));
    return item;
  }

  Future<List<Map<String, Object?>>> live() => db.query('transactions', where: 'deleted_at IS NULL');

  test('hand-off: the import runs now, records the entry once, takes the mark, offers Undo', () async {
    final item = await addAsk(1);
    expect(await repo.importQueuedNow(), kLineDone);
    final rows = await live();
    expect(rows, hasLength(1));
    expect(rows.single['display_code'], item.parsed!.code);
    expect(rows.single['classification_id'], cat);
    expect(marks.marks, isEmpty);
    expect(store.items, isEmpty);
    expect(toasted.single.rowId, rows.single['id']);
  });

  test('the same entry handed over twice (and then an ingest) is one row', () async {
    await addAsk(1);
    expect(await repo.importQueuedNow(), kLineDone);
    expect(await repo.importQueuedNow(), kLineDone); // the duplicate hand-off finds nothing left
    await repo.ingest(); // and the later import of the same queue too
    expect(await live(), hasLength(1));
    expect(toasted, hasLength(1));
  });

  test('a queued copy of an entry already written is dropped: still one row (late hand-off + queue drain)', () async {
    final item = await addAsk(1);
    await repo.importQueuedNow();
    // Kotlin left the entry queued as well (its answer was late): the mark comes back for an item that is gone.
    marks.marks[item.id] = _t0.subtract(const Duration(seconds: 30));
    await repo.ingest();
    expect(await live(), hasLength(1));
    expect(marks.marks, isEmpty); // dropped, not recorded again
  });

  test('late: the deadline has passed when the line reaches the step: nothing written, the mark stays, a later import records it', () async {
    await addAsk(1);
    final past = _t0.millisecondsSinceEpoch - 1;
    expect(await repo.importQueuedNow(deadlineMs: past), kLineLate);
    expect(await live(), isEmpty);
    expect(marks.marks, hasLength(1));
    expect(store.items, hasLength(1));
    expect(await repo.importQueuedNow(deadlineMs: _t0.millisecondsSinceEpoch + 1000), kLineDone);
    expect(await live(), hasLength(1));
  });

  test('late is decided when the step starts, after waiting behind a slow earlier step', () async {
    await addAsk(1);
    final slow = repo.refreshCategoryNames(); // occupies the line first
    var clockMs = _t0.millisecondsSinceEpoch;
    final late = repo.importQueuedNow(deadlineMs: clockMs - 5);
    await slow;
    expect(await late, kLineLate);
    expect(await live(), isEmpty);
  });

  test('a failing write keeps the mark and the item; a retry records it once', () async {
    await addAsk(1);
    failDb = 5; // the first import cannot reach the database
    expect(await repo.importQueuedNow(), kLineDone); // the import itself never throws
    expect(await live(), isEmpty);
    expect(marks.marks, hasLength(1));
    expect(store.items, hasLength(1));
    failDb = 0;
    await repo.importQueuedNow();
    expect(await live(), hasLength(1));
    expect(marks.marks, isEmpty);
  });

  test('killed after the row, before the mark goes: nothing is written twice, no half entry', () async {
    final item = await addAsk(1);
    marks.failNextRemove = true;
    await repo.importQueuedNow();
    expect(await live(), hasLength(1)); // the row is committed
    expect(marks.marks, hasLength(1)); // the mark is still there (the kill)
    expect(store.items, isEmpty); // the saved item is already gone
    await repo.importQueuedNow(); // the next import finds the mark with no item and drops it
    expect(await live(), hasLength(1));
    expect(marks.marks, isEmpty);
    expect((await db.rawQuery('PRAGMA integrity_check')).single.values.single, 'ok');
    expect((await live()).single['display_code'], item.parsed!.code);
  });

  test('the line runs imports one after the other, never overlapping', () async {
    await addAsk(1);
    await addAsk(7); // another Send Money row (6 is airtime, which is never an Ask first Yes)
    marks.readDelay = const Duration(milliseconds: 30);
    final a = repo.importQueuedNow();
    final b = repo.importQueuedNow();
    final c = repo.ingest();
    expect(await Future.wait([a, b]), [kLineDone, kLineDone]);
    await c;
    // Each step reads then finishes before the next one reads (a read of the second step never sits between the first
    // step's read and its remove).
    final log = marks.log.where((e) => e == 'read' || e == 'remove').toList();
    expect(log.first, 'read');
    final firstRemove = log.indexOf('remove');
    expect(firstRemove, 1, reason: 'step one: read then remove, nothing in between');
    expect(await live(), hasLength(2));
  });

  test('a disposed repository answers closed and writes nothing', () async {
    await addAsk(1);
    repo.dispose();
    expect(await repo.importQueuedNow(), 'closed');
    expect(await live(), isEmpty);
  });
}
