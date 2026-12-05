@Tags(['autoread'])
library;

// 0.2.3 H2 (the "Recorded ... Undo" alert): what the app tells Kotlin about a row the shared line recorded while the app is not
// in front, and the Undo of that row through the repository's own line (hand-off to the live app). Real in-memory database.
//  - alert once per recorded entry (a repeat hand-off, a late drain, an ingest: nothing more is told);
//  - not told while the app is in front (the in-app toast is used) and not for a normal ingest;
//  - undo once, undo twice, undo of a missing / deleted row, undo past its deadline, undo behind a slow step (goes through the
//    one line), undo racing a hand-off, undo touching only its own row; AppLine's two handlers.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/bridge/fake_autoread_bridge.dart';
import 'package:mmogo/autoread/data/pending_items_store.dart';
import 'package:mmogo/autoread/data/queued_yes.dart';
import 'package:mmogo/autoread/data/real_waiting_repository.dart';
import 'package:mmogo/autoread/line/app_line.dart';
import 'package:mmogo/autoread/line/line_channel.dart';
import 'package:mmogo/autoread/line/recorded_notice.dart';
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

class _Marks implements YesMarks {
  final Map<String, DateTime> marks = {};
  Duration readDelay = Duration.zero;
  @override
  Future<Map<String, DateTime>> read() async {
    if (readDelay > Duration.zero) await Future<void>.delayed(readDelay);
    return Map.of(marks);
  }

  @override
  Future<void> remove(Iterable<String> ids) async => ids.forEach(marks.remove);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late _Store store;
  late _Marks marks;
  late RealWaitingRepository repo;
  late List<QueuedYesRecorded> toasted;
  late List<RecordedNotice> told;
  late List<String> order;
  late int cat;
  var inFront = false;
  var failTell = false;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    inFront = false;
    failTell = false;
    order = [];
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
    told = [];
    final bridge = FakeAutoReadBridge(now: () => _t0);
    repo = RealWaitingRepository(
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
      onQueuedYes: toasted.addAll,
      inFront: () => inFront,
      onRecordedAway: (n) async {
        if (failTell) throw StateError('no channel');
        told.addAll(n);
      },
    );
  });
  tearDown(() async {
    AppLine.uninstall();
    repo.dispose();
    await db.close();
  });

  Future<WaitingItem> addAsk(int n, {ReceiverType type = ReceiverType.sendMoney, int? category}) async {
    final item = WaitingItem(
      id: heldIdFor(n),
      kind: WaitingKind.waitingCategory,
      heldAt: _t0.subtract(const Duration(minutes: 20)),
      parsed: sampleFields(n, _t0),
      hint: RuleHint(level: RuleLevel.askFirst, type: type, key: '0700000000', suggested: [category ?? cat]),
    );
    await store.put(item, generation: 1);
    marks.marks[item.id] = _t0.subtract(const Duration(minutes: 1));
    return item;
  }

  Future<List<Map<String, Object?>>> all() => db.query('transactions', orderBy: 'id');

  test('a row recorded by a hand-off while the app is NOT in front is told once, with plain labels', () async {
    final item = await addAsk(1);
    expect(await repo.importQueuedNow(), kLineDone);
    final row = (await all()).single;
    expect(told, hasLength(1));
    final n = told.single;
    expect(n.itemId, item.id);
    expect(n.rowId, row['id']);
    expect(n.amountCents, 120000);
    expect(n.automatic, isFalse); // a Yes: the alert stays quiet
    expect(n.name, 'Sample Pharmacy');
    expect(n.category, isNotNull); // the category's name, from the database
    expect(n.toMap().keys.toSet(), {'id', 'rowId', 'cents', 'auto', 'name', 'category'});
    expect(toasted, hasLength(1)); // the plain recorder callback still gets it (the headless writer's collector)
  });

  test('the notice never carries a number inside a name (a name with digits keeps only its plain words)', () {
    final n = RecordedNotice(itemId: heldIdFor(1), rowId: 3, amountCents: 100, automatic: true, name: 'Mama 0722123456 Mboga', category: '  ');
    expect(n.name, 'Mama Mboga');
    expect(n.category, isNull);
    expect(RecordedNotice(itemId: heldIdFor(1), rowId: 3, amountCents: 100, automatic: false, name: '0722***456').name, isNull);
  });

  test('what each kind shows: the plain payee label and the category, never the account number or a phone number', () async {
    // 1 = Send money, 3 = Paybill (account 123456), 4 = Buy Goods (invented samples of test/support/waiting_fakes.dart)
    await addAsk(1);
    // a category must belong to the group of the row's type (a database rule), so each kind gets its own group's category
    Future<int> inGroup(String code) async => (await db.rawQuery(
            'SELECT c.id FROM classifications c JOIN classification_groups g ON g.id = c.group_id WHERE g.code = ? AND c.active = 1 ORDER BY c.id LIMIT 1',
            [code]))
        .first['id']! as int;
    await addAsk(3, type: ReceiverType.payBill, category: await inGroup('PAYBILL'));
    await addAsk(4, type: ReceiverType.buyGoods, category: await inGroup('BUY_GOODS'));
    await repo.importQueuedNow();
    final byItem = {for (final t in told) t.itemId: t};
    expect(byItem[heldIdFor(1)]!.name, 'Sample Pharmacy');
    expect(byItem[heldIdFor(3)]!.name, 'Sample Power Co'); // the biller, not the account
    expect(byItem[heldIdFor(4)]!.name, 'Sample Grocer'); // the till's name
    for (final t in told) {
      final text = t.toMap().values.join('|');
      expect(text, isNot(contains('123456')), reason: 'paybill account');
      expect(text, isNot(contains('0700000')), reason: 'phone number');
      expect(RegExp(r'[0-9*]').hasMatch(t.name ?? ''), isFalse);
      expect(t.category, isNotNull);
    }
  });

  test('the same entry handed over twice, then an ingest: ONE row and ONE notice', () async {
    await addAsk(1);
    await repo.importQueuedNow();
    await repo.importQueuedNow();
    await repo.ingest();
    expect(await all(), hasLength(1));
    expect(told, hasLength(1));
  });

  test('a late copy of an entry already written (the mark comes back) tells nothing more', () async {
    final item = await addAsk(1);
    await repo.importQueuedNow();
    marks.marks[item.id] = _t0.subtract(const Duration(seconds: 30));
    await repo.importQueuedNow();
    expect(await all(), hasLength(1));
    expect(told, hasLength(1));
  });

  test('while the app is IN FRONT nothing is told (the in-app toast is used)', () async {
    await addAsk(1);
    inFront = true;
    await repo.importQueuedNow();
    expect(await all(), hasLength(1));
    expect(told, isEmpty);
  });

  test('a normal ingest (open / resume) tells nothing, even when the app is not in front', () async {
    await addAsk(1);
    inFront = false;
    await repo.ingest();
    expect(await all(), hasLength(1));
    expect(told, isEmpty);
  });

  test('a failure to tell Kotlin never undoes or blocks the write', () async {
    await addAsk(1);
    failTell = true;
    expect(await repo.importQueuedNow(), kLineDone);
    expect(await all(), hasLength(1));
    expect(told, isEmpty);
  });

  test('undo once: that row goes to Recently deleted (soft delete), nothing is removed', () async {
    await addAsk(1);
    await repo.importQueuedNow();
    final id = told.single.rowId;
    expect(await repo.undoRowNow(id), kLineDone);
    final rows = await all();
    expect(rows, hasLength(1));
    expect(rows.single['deleted_at'], isNotNull);
  });

  test('undo twice: the second says gone and does not move the 1 hour window', () async {
    await addAsk(1);
    await repo.importQueuedNow();
    final id = told.single.rowId;
    await repo.undoRowNow(id);
    final stamp = (await all()).single['deleted_at'];
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(await repo.undoRowNow(id), kLineGone);
    expect((await all()).single['deleted_at'], stamp);
  });

  test('undo when the row is already deleted (removed in the app) or never existed: gone, nothing changes', () async {
    await addAsk(1);
    await repo.importQueuedNow();
    final id = told.single.rowId;
    await db.update('transactions', {'deleted_at': 12345}, where: 'id = ?', whereArgs: [id]);
    expect(await repo.undoRowNow(id), kLineGone);
    expect((await all()).single['deleted_at'], 12345);
    expect(await repo.undoRowNow(id + 500), kLineGone);
    expect(await all(), hasLength(1));
  });

  test('undo touches only its own row', () async {
    await addAsk(1);
    await addAsk(5);
    await repo.importQueuedNow();
    expect(await all(), hasLength(2));
    await repo.undoRowNow(told.first.rowId);
    final after = await all();
    expect(after.where((r) => r['id'] == told.first.rowId).single['deleted_at'], isNotNull);
    expect(after.where((r) => r['id'] == told.last.rowId).single['deleted_at'], isNull);
  });

  test('undo past its deadline does nothing (late); with time left it is done', () async {
    await addAsk(1);
    await repo.importQueuedNow();
    final id = told.single.rowId;
    expect(await repo.undoRowNow(id, deadlineMs: _t0.millisecondsSinceEpoch - 1), kLineLate);
    expect((await all()).single['deleted_at'], isNull);
    expect(await repo.undoRowNow(id, deadlineMs: _t0.millisecondsSinceEpoch + 1000), kLineDone);
  });

  test('a disposed repository does nothing for an undo (closed)', () async {
    await addAsk(1);
    await repo.importQueuedNow();
    final id = told.single.rowId;
    repo.dispose();
    expect(await repo.undoRowNow(id), 'closed');
    expect((await all()).single['deleted_at'], isNull);
  });

  test('undo goes through the ONE line: behind a slow step it waits its turn (never beside it)', () async {
    await addAsk(1);
    await repo.importQueuedNow();
    final id = told.single.rowId;
    marks.readDelay = const Duration(milliseconds: 150); // the next import step holds the line for a while
    await addAsk(5);
    final slow = repo.importQueuedNow().then((_) => order.add('import-done'));
    final undo = repo.undoRowNow(id).then((r) {
      order.add('undo-$r');
      return r;
    });
    expect(await undo, kLineDone);
    await slow;
    expect(order, ['import-done', 'undo-done']); // the undo started only after the import ended
    expect((await all()).where((r) => r['deleted_at'] == null), hasLength(1)); // entry 5 live, entry 1 removed
  });

  test('undo races a hand-off: both end, the new entry is recorded once, only the old row is removed', () async {
    await addAsk(1);
    await repo.importQueuedNow();
    final id = told.single.rowId;
    await addAsk(5);
    final results = await Future.wait([repo.undoRowNow(id), repo.importQueuedNow(), repo.undoRowNow(id)]);
    expect(results, [kLineDone, kLineDone, kLineGone]);
    final rows = await all();
    expect(rows, hasLength(2));
    expect(rows.where((r) => r['deleted_at'] == null), hasLength(1));
    expect(told, hasLength(2));
  });

  test('AppLine.handOffUndo: not ready is an error; a bad row is an error; a good one answers done then gone', () async {
    await expectLater(AppLine.handOffUndo({'rowId': 1}), throwsStateError);
    AppLine.repository = repo;
    await expectLater(AppLine.handOffUndo({'rowId': 0}), throwsArgumentError);
    await expectLater(AppLine.handOffUndo(null), throwsArgumentError);
    await addAsk(1);
    await repo.importQueuedNow();
    final id = told.single.rowId;
    expect(await AppLine.handOffUndo({'rowId': id, 'deadline': _t0.millisecondsSinceEpoch + 5000}), kLineDone);
    expect(await AppLine.handOffUndo({'rowId': id}), kLineGone);
  });

  test('AppLine routes the hand-off calls from Kotlin and reports recorded rows to Kotlin over the channel', () async {
    const ch = MethodChannel('test/line_h2');
    final sent = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      sent.add(call);
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
    AppLine.install(channel: ch);
    AppLine.repository = repo;
    await addAsk(1);
    Future<ByteData?> fromKotlin(String method, Object? args) {
      final data = const StandardMethodCodec().encodeMethodCall(MethodCall(method, args));
      final done = Completer<ByteData?>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(ch.name, data, done.complete);
      return done.future;
    }

    Object? decode(ByteData? reply) => const StandardMethodCodec().decodeEnvelope(reply!);
    expect(decode(await fromKotlin(kLineImportQueued, {'deadline': _t0.millisecondsSinceEpoch + 5000})), kLineDone);
    expect(await all(), hasLength(1));
    final rowId = told.single.rowId;
    expect(decode(await fromKotlin(kLineUndoRecorded, {'rowId': rowId, 'deadline': _t0.millisecondsSinceEpoch + 5000})), kLineDone);
    expect(decode(await fromKotlin(kLineUndoRecorded, {'rowId': rowId})), kLineGone);
    // Dart -> Kotlin: what the repository tells (the app's wiring passes AppLine.reportRecorded).
    await AppLine.reportRecorded([RecordedNotice(itemId: heldIdFor(1), rowId: 9, amountCents: 500, automatic: true, name: 'Ann', category: 'Food')]);
    expect(sent.single.method, kLineRecorded);
    expect((sent.single.arguments as Map)['rowId'], 9);
    expect((sent.single.arguments as Map)['auto'], true);
  });

  test('reportRecorded with no channel (a test, another platform) does nothing and does not throw', () async {
    await AppLine.reportRecorded([RecordedNotice(itemId: heldIdFor(1), rowId: 9, amountCents: 500, automatic: false)]);
  });
}
