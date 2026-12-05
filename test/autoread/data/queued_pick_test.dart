@Tags(['autoread'])
library;

// 0.2.3 F1b: a category tapped on the suggestion alert after a Parse tap. Kotlin queues ONE mark
// ("pick:CATEGORY:MS" under the item's Yes key); the app records it at the next ingest after its own re-check.
// Must-pass cases (contract part C): one tap = one entry (double tap, stale alert after the item is gone, inactive
// category -> nothing written), wrong person guard, Undo still works, Paybill never. Real in-memory database,
// made-up names, codes and numbers only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/bridge/fake_autoread_bridge.dart';
import 'package:mmogo/autoread/data/pending_items_store.dart';
import 'package:mmogo/autoread/data/queued_pick.dart';
import 'package:mmogo/autoread/data/queued_yes.dart';
import 'package:mmogo/autoread/data/real_waiting_repository.dart';
import 'package:mmogo/autoread/model/rule_hint.dart';
import 'package:mmogo/autoread/model/waiting_item.dart';
import 'package:mmogo/autoread/rules/fake_undone_codes.dart';
import 'package:mmogo/autoread/rules/rule_model.dart';
import 'package:mmogo/autoread/service/autoread_service.dart';
import 'package:mmogo/data/db/schema.dart';
import 'package:mmogo/domain/parsing/parsed_sms_fields.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/waiting_fakes.dart';

final _t0 = DateTime(2026, 12, 1, 18, 30);

/// Keeps the hint (the shared in-memory stand-in drops it).
class _HintStore implements PendingItemsStore {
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

ParsedSmsFields _pochi(int n) => ParsedSmsFields(
      code: 'SAMPLEPO${n.toString().padLeft(2, '0')}',
      sourceType: SmsSourceType.pochi,
      amountCents: 5000,
      transactionCostCents: 0,
      counterpartyLabel: 'SAMPLE  VENDOR',
      counterpartyPhone: null,
      paybillAccountNumber: null,
      transactionOccurredAt: _t0.millisecondsSinceEpoch,
    );

WaitingItem _item(int n, ParsedSmsFields p, RuleHint? hint, {WaitingKind kind = WaitingKind.waitingCategory}) =>
    WaitingItem(id: heldIdFor(n), kind: kind, heldAt: _t0.subtract(const Duration(minutes: 5)), parsed: p, hint: hint);

RuleHint _sg(ReceiverType t, List<int> s, {String key = '0700000001', RuleLevel level = RuleLevel.suggested}) =>
    RuleHint(level: level, type: t, key: key, suggested: s);

void main() {
  group('the mark value', () {
    test('reads "pick:CATEGORY:MS"; a Yes number, an automatic mark and malformed values are not picks', () {
      final m = pickMarkOf(pickMarkValue(7, _t0.millisecondsSinceEpoch))!;
      expect(m.categoryId, 7);
      expect(m.at, _t0);
      for (final bad in <Object?>[123, 'auto:123', 'pick:', 'pick:7', 'pick:x:1', 'pick:0:1', 'pick:-3:1', 'pick:7:1:2', null]) {
        expect(pickMarkOf(bad), isNull, reason: '$bad');
      }
    });
  });

  group('pickQueuedPicks (pure)', () {
    final now = _t0;
    final fresh = now.subtract(const Duration(minutes: 2));
    final sm = _item(1, sampleFields(1, now), _sg(ReceiverType.sendMoney, [7, 9]));

    QueuedYesPlan plan(List<WaitingItem> items, Map<String, PickMark> marks, {Set<String> undone = const {}}) =>
        pickQueuedPicks(items: items, marks: marks, undoneCodes: undone, now: now);

    test('a fresh pick of one of the item\'s own suggestions is recorded into that category', () {
      final p = plan([sm], {sm.id: PickMark(9, fresh)});
      expect(p.picks.single.item.id, sm.id);
      expect(p.picks.single.categoryId, 9);
      expect(p.drop, isEmpty);
    });

    test('wrong person guard: a category that is not one of THIS item\'s suggestions is dropped', () {
      final p = plan([sm], {sm.id: PickMark(8, fresh)});
      expect(p.picks, isEmpty);
      expect(p.drop, [sm.id]);
    });

    test('a hint of another kind than the payment is dropped (same person check)', () {
      final other = _item(2, sampleFields(1, now), _sg(ReceiverType.pochi, [7], key: 'SAMPLE'));
      expect(plan([other], {other.id: PickMark(7, fresh)}).drop, [other.id]);
    });

    test('stale alert: the item is gone (recorded or removed) -> dropped, nothing recorded', () {
      final p = plan(const [], {heldIdFor(5): PickMark(7, fresh)});
      expect(p.picks, isEmpty);
      expect(p.drop, [heldIdFor(5)]);
    });

    test('Ask first or Auto-record items are not picks; Paybill never; no hint never', () {
      final ask = _item(3, sampleFields(1, now), _sg(ReceiverType.sendMoney, [7], level: RuleLevel.askFirst));
      final auto = _item(4, sampleFields(1, now), _sg(ReceiverType.sendMoney, [7], level: RuleLevel.autoRecord));
      final pb = _item(5, sampleFields(3, now), _sg(ReceiverType.payBill, [7], key: 'SAMPLE POWER CO#123456'));
      final none = _item(6, sampleFields(1, now), null);
      final p = plan([ask, auto, pb, none], {for (final i in [ask, auto, pb, none]) i.id: PickMark(7, fresh)});
      expect(p.picks, isEmpty);
      expect(p.drop.toSet(), {ask.id, auto.id, pb.id, none.id});
    });

    test('expired (24 h), from the future, or an undone code -> dropped', () {
      expect(plan([sm], {sm.id: PickMark(7, now.subtract(const Duration(hours: 24)))}).picks, isEmpty);
      expect(plan([sm], {sm.id: PickMark(7, now.add(const Duration(minutes: 1)))}).picks, isEmpty);
      expect(plan([sm], {sm.id: PickMark(7, fresh)}, undone: {sm.parsed!.code}).picks, isEmpty);
    });

    test('Pochi (keyed by name) and Till items with suggestions are picks', () {
      final po = _item(7, _pochi(1), _sg(ReceiverType.pochi, [4], key: 'SAMPLE VENDOR'));
      final bg = _item(8, sampleFields(4, now), _sg(ReceiverType.buyGoods, [4], key: 'SAMPLE GROCER'));
      expect(plan([po, bg], {po.id: PickMark(4, fresh), bg.id: PickMark(4, fresh)}).picks, hasLength(2));
    });
  });

  group('the repository at ingest (real database)', () {
    late Database db;
    late _HintStore store;
    late FakeUndoneCodes undone;
    late RealWaitingRepository repo;
    late List<QueuedYesRecorded> toasted;
    late FakeAutoReadBridge bridge;
    late int smCat;
    late int smCat2;
    late int pochiCat;

    Future<int> catOf(String group, {int skip = 0}) async => (await db.rawQuery(
            'SELECT c.id FROM classifications c JOIN classification_groups g ON g.id = c.group_id '
            'WHERE g.code = ? AND c.active = 1 ORDER BY c.id LIMIT 1 OFFSET ?',
            [group, skip]))
        .first['id']! as int;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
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
      smCat = await catOf('SEND_MONEY');
      smCat2 = await catOf('SEND_MONEY', skip: 1);
      pochiCat = await catOf('POCHI_LA_BIASHARA');
      store = _HintStore();
      undone = FakeUndoneCodes();
      toasted = [];
      bridge = FakeAutoReadBridge(now: () => _t0);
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
        undoneCodes: undone,
        onQueuedYes: toasted.addAll,
        // pickMarks: null = the real preference store, written here the way Kotlin writes it.
      );
    });
    tearDown(() async {
      repo.dispose();
      await db.close();
    });

    Future<void> tap(String id, int cat, {DateTime? at}) async {
      final p = await SharedPreferences.getInstance();
      await p.setString('$kYesMarkPrefix$id', pickMarkValue(cat, (at ?? _t0.subtract(const Duration(minutes: 1))).millisecondsSinceEpoch));
    }

    Future<String?> markOf(String id) async => (await SharedPreferences.getInstance()).getString('$kYesMarkPrefix$id');
    Future<List<Map<String, Object?>>> live() => db.query('transactions', where: 'deleted_at IS NULL');

    Future<WaitingItem> addSm(int n, List<int> suggested) async {
      final item = _item(n, sampleFields(1, _t0), _sg(ReceiverType.sendMoney, suggested));
      await store.put(item, generation: 1);
      return item;
    }

    test('one tap = one entry in the tapped category, the item leaves, its alert is cleared, Undo works', () async {
      final item = await addSm(1, [smCat2, smCat]);
      await tap(item.id, smCat);
      await repo.ingest();
      final rows = await live();
      expect(rows, hasLength(1));
      expect(rows.single['classification_id'], smCat);
      expect(rows.single['display_code'], item.parsed!.code);
      expect(toasted.single.rowId, rows.single['id']);
      expect(toasted.single.automatic, isFalse);
      expect(toasted.single.pick, isTrue); // W1: the pick carries its path, so the notice says "from the alert"
      expect(store.items, isEmpty);
      expect(await markOf(item.id), isNull);
      expect(bridge.cancelledAlerts, contains(item.id));

      await repo.ingest(); // a second open records nothing more
      expect(await live(), hasLength(1));

      await repo.undoQueuedYes(toasted.single);
      expect(await live(), isEmpty);
    });

    test('double tap / late second mark after the import: still one entry (the item is gone, the mark is dropped)', () async {
      final item = await addSm(1, [smCat]);
      await tap(item.id, smCat);
      await repo.ingest();
      await tap(item.id, smCat); // a stale alert tapped again after the item was recorded
      await repo.ingest();
      expect(await live(), hasLength(1));
      expect(await markOf(item.id), isNull);
    });

    test('inactive category -> nothing written, the item keeps waiting, the mark is dropped', () async {
      final item = await addSm(1, [smCat]);
      await db.update('classifications', {'active': 0}, where: 'id = ?', whereArgs: [smCat]);
      await tap(item.id, smCat);
      await repo.ingest();
      expect(await live(), isEmpty);
      expect(store.items, hasLength(1));
      expect(await markOf(item.id), isNull);
    });

    test('wrong person guard at import: a category not offered to this item records nothing', () async {
      final item = await addSm(1, [smCat2]);
      await tap(item.id, smCat);
      await repo.ingest();
      expect(await live(), isEmpty);
      expect(store.items, hasLength(1));
    });

    test('an undone code is not recorded by a late pick', () async {
      final item = await addSm(1, [smCat]);
      await undone.add(item.parsed!.code, now: _t0);
      await tap(item.id, smCat);
      await repo.ingest();
      expect(await live(), isEmpty);
    });

    test('a Pochi item (keyed by name) records its pick as Pochi', () async {
      final item = _item(2, _pochi(2), _sg(ReceiverType.pochi, [pochiCat], key: 'SAMPLE VENDOR'));
      await store.put(item, generation: 1);
      await tap(item.id, pochiCat);
      await repo.ingest();
      final rows = await live();
      expect(rows, hasLength(1));
      expect(rows.single['source_type'], 'POCHI_LA_BIASHARA');
      expect(rows.single['classification_id'], pochiCat);
    });

    test('a Yes mark (number) and a pick are read by their own readers only', () async {
      final p = await SharedPreferences.getInstance();
      await p.setInt('$kYesMarkPrefix${heldIdFor(1)}', _t0.millisecondsSinceEpoch);
      await p.setString('$kYesMarkPrefix${heldIdFor(2)}', pickMarkValue(3, _t0.millisecondsSinceEpoch));
      expect((await PrefsPickMarks().read()).keys, [heldIdFor(2)]);
      expect((await PrefsYesMarks().read()).keys, [heldIdFor(1)]);
      expect((await PrefsAutoMarks().read()), isEmpty);
      await PrefsPickMarks().remove([heldIdFor(1), heldIdFor(2)]);
      expect(p.getInt('$kYesMarkPrefix${heldIdFor(1)}'), isNotNull); // a Yes is never removed by the pick reader
      expect(p.get('$kYesMarkPrefix${heldIdFor(2)}'), isNull);
    });
  });
}
