// 0.2.3 (PM 01-12-2026): "Pochi = Send Money" rules, keyed by the NAME (no phone), plus the F1b chip ids a Parse tap
// sends to Kotlin. Contract part C must-pass cases: Pochi name with Ask first and Auto-record rules, remembered
// Send Money name, Kotlin and Dart agree on the Pochi kind (the shared parity table; Kotlin self-check runs it too).
// Made-up names, codes, numbers and link only. Kotlin is a pretend runner over the headless channel.
@Tags(['autoread'])
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/background/arrival_gate.dart';
import 'package:mmogo/autoread/background/parse_entry.dart';
import 'package:mmogo/autoread/bridge/fake_autoread_bridge.dart';
import 'package:mmogo/autoread/data/hard_rule_arrival.dart';
import 'package:mmogo/autoread/data/pending_items_store.dart';
import 'package:mmogo/autoread/data/queued_yes.dart' show kCategoryNamesKey;
import 'package:mmogo/autoread/history/fake_history_reader.dart';
import 'package:mmogo/autoread/history/rule_labeler.dart';
import 'package:mmogo/autoread/logic/remembered_name.dart';
import 'package:mmogo/autoread/model/rule_hint.dart';
import 'package:mmogo/autoread/model/waiting_item.dart';
import 'package:mmogo/autoread/rules/fake_rule_store.dart';
import 'package:mmogo/autoread/rules/hard_rule_decision.dart';
import 'package:mmogo/autoread/rules/receiver_key.dart';
import 'package:mmogo/autoread/rules/rule_codec.dart';
import 'package:mmogo/autoread/rules/rule_model.dart';
import 'package:mmogo/autoread/service/autoread_service.dart';
import 'package:mmogo/data/prefs/recipient_memory.dart';
import 'package:mmogo/domain/parsing/name_only_resolver.dart';
import 'package:mmogo/domain/parsing/parse_result.dart';
import 'package:mmogo/domain/parsing/parsed_sms_fields.dart';
import 'package:mmogo/domain/parsing/sms_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/parsing/sample_messages.dart';
import '../../support/pending_store_stand_in.dart';

const _id = 'b1b2c3d4e5f60718293a4b5c6d7e8f91';
const _channel = MethodChannel(kBackgroundChannel);
const _phone = '0712345678'; // the invented phone in kSampleSendMoney
const _name = 'FAKENAME TESTPERSON'; // the rule key of the Pochi text below (spaces collapsed, upper case)
final _at = DateTime(2026, 12, 1);

// A Pochi-style text (name only, no phone, no account): double space in the name and a balances-link trailer.
const _pochiText = 'ZZQ9A8B7C6 Confirmed. Ksh100.00 sent to FAKENAME  TESTPERSON on 28/11/26 at 7:55 PM. '
    'New M-PESA balance is Ksh316.26. Transaction cost, Ksh0.00. Amount you can transact '
    'within the day is 499,585.00. See all your balances now https://example.invalid/abc12';

ParsedSmsFields _pochiFields() => (SmsParser.parse(_pochiText) as ParseSuccess).fields;

String _memoryJson(Map<String, String> typeByKey) =>
    jsonEncode({for (final e in typeByKey.entries) e.key: {'t': e.value, 'at': 1}});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('the Pochi rule kind and key', () {
    test('Dart ruleKindOfSource covers Pochi (Kotlin mirror pinned by hard_rule_parity_cases.json)', () {
      expect(ruleKindOfSource(SmsSourceType.pochi), ReceiverType.pochi);
      expect(ruleKindOfSource(SmsSourceType.agentWithdrawal), isNull);
      expect(ruleKindOfSource(SmsSourceType.airtime), isNull);
    });

    test('the parsed Pochi name gives the name key', () {
      final f = _pochiFields();
      expect(f.sourceType, SmsSourceType.pochi);
      expect(receiverKey(ReceiverType.pochi, name: f.counterpartyLabel, pochiRemembered: true), _name);
    });

    test('isPochiPerson: every name EXCEPT one remembered as Send Money; empty never', () async {
      SharedPreferences.setMockInitialValues({
        RecipientMemory.prefsKey: _memoryJson({'SAMPLE SENDER': 'SEND_MONEY', 'SAMPLE VENDOR': 'POCHI_LA_BIASHARA'}),
      });
      expect(await isPochiPerson('Never  Seen'), isTrue, reason: 'a default Pochi counts (not remembered)');
      expect(await isPochiPerson('sample vendor'), isTrue);
      expect(await isPochiPerson('Sample Sender'), isFalse);
      expect(await isPochiPerson('   '), isFalse);
    });
  });

  group('the labeler keys a Pochi person by name', () {
    test('Ask first Pochi name: an Ask first hint of kind Pochi with its category', () async {
      final rules = FakeRuleStore();
      await rules.setLevel(ReceiverType.pochi, _name, name: 'Fakename', level: RuleLevel.askFirst, categoryId: 5, at: _at);
      final hint = await RuleLabeler(rules: rules, history: FakeHistoryReader(), live: true).label(_pochiFields());
      expect(hint, RuleHint(level: RuleLevel.askFirst, type: ReceiverType.pochi, key: _name, suggested: const [5]));
    });

    test('Auto-record Pochi name, live: an auto hint (Pochi may hold Auto-record)', () async {
      final rules = FakeRuleStore();
      await rules.setLevel(ReceiverType.pochi, _name, name: 'Fakename', level: RuleLevel.autoRecord, categoryId: 5, at: _at);
      final hint = await RuleLabeler(rules: rules, history: FakeHistoryReader(), live: true, paused: () async => false)
          .label(_pochiFields());
      expect(hint?.level, RuleLevel.autoRecord);
      expect(hint?.type, ReceiverType.pochi);
      expect(hint?.suggested, [5]);
    });

    test('Suggested Pochi name with history: suggestions from the PO history of that name', () async {
      final hint = await RuleLabeler(
              rules: FakeRuleStore(), history: FakeHistoryReader(history: {'PO.$_name': [6, 4]}), live: true)
          .label(_pochiFields());
      expect(hint, RuleHint(level: RuleLevel.suggested, type: ReceiverType.pochi, key: _name, suggested: const [6, 4]));
    });

    test('the import re-check accepts a Pochi auto item whose name rule still records', () async {
      final rule = ReceiverRule(
          type: ReceiverType.pochi, key: _name, name: 'Fakename', level: RuleLevel.autoRecord, categoryId: 5, created: _at, changed: _at);
      final item = WaitingItem(
          id: _id,
          kind: WaitingKind.waitingCategory,
          heldAt: _at,
          parsed: _pochiFields(),
          hint: const RuleHint(level: RuleLevel.autoRecord, type: ReceiverType.pochi, key: _name, suggested: [5]));
      final stored = {ruleStorageKey(ReceiverType.pochi, _name): encodeRule(rule)};
      expect(arrivalMayRecord(item, (k) => stored[k]), isTrue);
    });
  });

  group('a remembered answer for a name', () {
    test('remembered Send Money turns the parsed Pochi into Send Money (as on paste: no name, no phone)', () async {
      final out = await applyRememberedName(_pochiFields(), (_) async => const RecipientRule(type: SmsSourceType.sendMoney, at: 1));
      expect(out.sourceType, SmsSourceType.sendMoney);
      expect(out.counterpartyLabel, isNull);
      expect(out.counterpartyPhone, isNull);
      expect(out.code, 'ZZQ9A8B7C6');
      expect(out.amountCents, 10000);
    });

    test('remembered Pochi, not remembered, or an unreadable memory: stays Pochi; other kinds untouched', () async {
      final f = _pochiFields();
      expect(await applyRememberedName(f, (_) async => const RecipientRule(type: SmsSourceType.pochi, at: 1)), same(f));
      expect(await applyRememberedName(f, (_) async => null), same(f));
      expect(await applyRememberedName(f, (_) async => throw StateError('memory')), same(f));
      final sm = (SmsParser.parse(kSampleSendMoney) as ParseSuccess).fields;
      var asked = 0;
      expect(await applyRememberedName(sm, (_) async {
        asked++;
        return const RecipientRule(type: SmsSourceType.pochi, at: 1);
      }), same(sm));
      expect(asked, 0);
    });

    test('auto-read (the real service and the real memory) stores a remembered Send Money name as Send Money', () async {
      SharedPreferences.setMockInitialValues({RecipientMemory.prefsKey: _memoryJson({_name: 'SEND_MONEY'})});
      final bridge = FakeAutoReadBridge(now: () => _at);
      final store = InMemoryPendingStore();
      final svc = AutoReadService(bridge: bridge, store: store, savedCodes: const NoSavedCodes(), now: () => _at);
      bridge.hold(_id, _pochiText, _at);
      expect(await svc.parse(_id), ParseOutcome.parsed);
      expect((await store.list()).single.parsed!.sourceType, SmsSourceType.sendMoney);
    });

    test('a default Pochi is NOT remembered by auto-read (the memory is untouched)', () async {
      SharedPreferences.setMockInitialValues({});
      final bridge = FakeAutoReadBridge(now: () => _at);
      final store = InMemoryPendingStore();
      final svc = AutoReadService(bridge: bridge, store: store, savedCodes: const NoSavedCodes(), now: () => _at);
      bridge.hold(_id, _pochiText, _at);
      expect(await svc.parse(_id), ParseOutcome.parsed);
      expect((await store.list()).single.parsed!.sourceType, SmsSourceType.pochi);
      expect(await RecipientMemory().list(), isEmpty);
    });
  });

  group('the headless run (arrival and Parse tap)', () {
    late Map<Object?, Object?> done;
    late int acks;
    late String held;

    Future<Object?> handle(MethodCall call) async {
      switch (call.method) {
        case 'peekHeld':
          return <String, Object?>{'id': _id, 'body': held, 'receivedAtMs': DateTime.now().millisecondsSinceEpoch};
        case 'claim':
          return true;
        case 'release':
          return null;
        case 'ackHeld':
          acks++;
          return 'acked';
        case 'done':
          done = Map<Object?, Object?>.of(call.arguments as Map);
          return null;
      }
      throw MissingPluginException();
    }

    Future<int> storedCount() async {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      return p.getKeys().where((k) => k.startsWith(kPendingItemPrefix)).length;
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      done = {};
      acks = 0;
      held = _pochiText;
      messenger.setMockMethodCallHandler(_channel, handle);
    });
    tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    RuleLabeler lab(FakeRuleStore rules, {Map<String, List<int>>? history}) => RuleLabeler(
        rules: rules, history: FakeHistoryReader(history: history), paused: () async => false, live: true);

    test('arrival, Pochi name on Ask first: parsed on arrival, acked, asks with its category', () async {
      final rules = FakeRuleStore();
      await rules.setLevel(ReceiverType.pochi, _name, name: 'Fakename', level: RuleLevel.askFirst, categoryId: 5, at: _at);
      await runBackgroundEntry([_id, kArrivalArg], channel: _channel, labeler: lab(rules));
      expect(done['outcome'], kBgParsed);
      expect(done['askCategoryId'], 5);
      expect(acks, 1);
      expect(await storedCount(), 1);
    });

    test('arrival, Pochi name on Auto-record: parsed on arrival (Kotlin decides the record again)', () async {
      final rules = FakeRuleStore();
      await rules.setLevel(ReceiverType.pochi, _name, name: 'Fakename', level: RuleLevel.autoRecord, categoryId: 5, at: _at);
      await runBackgroundEntry([_id, kArrivalArg], channel: _channel, labeler: lab(rules));
      expect(done['outcome'], kBgParsed);
      expect(acks, 1);
      final p = await SharedPreferences.getInstance();
      final item = decodePendingItem(p.getString('$kPendingItemPrefix$_id')!)!;
      expect(item.hint?.level, RuleLevel.autoRecord);
      expect(item.hint?.type, ReceiverType.pochi);
    });

    test('arrival, the name is remembered as Send Money: no Pochi rule applies (Tap Parse, nothing stored)', () async {
      SharedPreferences.setMockInitialValues({RecipientMemory.prefsKey: _memoryJson({_name: 'SEND_MONEY'})});
      final rules = FakeRuleStore();
      await rules.setLevel(ReceiverType.pochi, _name, name: 'Fakename', level: RuleLevel.askFirst, categoryId: 5, at: _at);
      await runBackgroundEntry([_id, kArrivalArg], channel: _channel, labeler: lab(rules));
      expect(done['outcome'], kBgSuggested);
      expect(acks, 0);
      expect(await storedCount(), 0);
    });

    test('F1b: a Parse tap on a Suggested person with history sends the chip ids (most used LAST)', () async {
      held = kSampleSendMoney;
      SharedPreferences.setMockInitialValues({kCategoryNamesKey: jsonEncode({'3': 'Sample Food', '4': 'Sample Rent'})});
      await runBackgroundEntry([_id], channel: _channel, labeler: lab(FakeRuleStore(), history: {'SM.$_phone': [4, 3]}));
      expect(done['outcome'], kBgParsed);
      expect(done['chipIds'], [3, 4]);
      expect(done.containsKey('askCategoryId'), isFalse);
    });

    test('F1b: a Pochi name with history gets chips too', () async {
      SharedPreferences.setMockInitialValues({kCategoryNamesKey: jsonEncode({'6': 'Sample Snacks'})});
      await runBackgroundEntry([_id], channel: _channel, labeler: lab(FakeRuleStore(), history: {'PO.$_name': [6]}));
      expect(done['chipIds'], [6]);
    });

    test('F1b: an inactive category (no name written) is dropped; no names at all = no chips', () async {
      held = kSampleSendMoney;
      SharedPreferences.setMockInitialValues({kCategoryNamesKey: jsonEncode({'3': 'Sample Food'})});
      await runBackgroundEntry([_id], channel: _channel, labeler: lab(FakeRuleStore(), history: {'SM.$_phone': [4, 3]}));
      expect(done['chipIds'], [3]);

      SharedPreferences.setMockInitialValues({});
      done = {};
      await runBackgroundEntry([_id], channel: _channel, labeler: lab(FakeRuleStore(), history: {'SM.$_phone': [4, 3]}));
      expect(done['outcome'], kBgParsed);
      expect(done.containsKey('chipIds'), isFalse);
    });

    test('F1b: Paybill never gets chips; an Ask first person asks instead of chips', () async {
      held = kSamplePaybill;
      SharedPreferences.setMockInitialValues({kCategoryNamesKey: jsonEncode({'3': 'Sample Food', '4': 'Sample Rent'})});
      await runBackgroundEntry([_id], channel: _channel, labeler: lab(FakeRuleStore(), history: {'PB.SAMPLE POWER CO#998877': [4, 3]}));
      expect(done['outcome'], kBgParsed);
      expect(done.containsKey('chipIds'), isFalse);

      held = kSampleSendMoney;
      done = {};
      SharedPreferences.setMockInitialValues({kCategoryNamesKey: jsonEncode({'3': 'Sample Food', '4': 'Sample Rent'})});
      final rules = FakeRuleStore();
      await rules.setLevel(ReceiverType.sendMoney, _phone, name: 'Jane', level: RuleLevel.askFirst, categoryId: 4, at: _at);
      await runBackgroundEntry([_id], channel: _channel, labeler: lab(rules, history: {'SM.$_phone': [4, 3]}));
      expect(done['askCategoryId'], 4);
      expect(done.containsKey('chipIds'), isFalse);
    });

    test('chipIdsOf is the in-app chip rule on the item\'s own hint', () {
      WaitingItem it(SmsSourceType s, RuleHint? h) => WaitingItem(
          id: _id,
          kind: WaitingKind.waitingCategory,
          heldAt: _at,
          parsed: ParsedSmsFields(
              code: 'SAMPLE0001',
              sourceType: s,
              amountCents: 100,
              transactionCostCents: 0,
              counterpartyLabel: 'X',
              counterpartyPhone: null,
              paybillAccountNumber: null,
              transactionOccurredAt: 1),
          hint: h);
      const sg = RuleHint(level: RuleLevel.suggested, type: ReceiverType.buyGoods, key: 'X', suggested: [9, 8]);
      expect(chipIdsOf(it(SmsSourceType.buyGoods, sg), {8, 9}), [8, 9]);
      expect(chipIdsOf(it(SmsSourceType.buyGoods, sg), {9}), [9]);
      expect(chipIdsOf(it(SmsSourceType.sendMoney, sg), {8, 9}), isEmpty, reason: 'hint kind differs from the payment');
      expect(chipIdsOf(it(SmsSourceType.buyGoods, null), {8, 9}), isEmpty);
    });
  });
}
