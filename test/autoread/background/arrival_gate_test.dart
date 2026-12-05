// 0.2.3 F1: the arrival peek. A parse Kotlin starts on arrival stores and acks ONLY for an Ask first or
// Auto-record person; everyone else ends as "suggested" with nothing stored and nothing acked (Kotlin then
// posts the Tap Parse pop-up). Invented messages, names, codes and numbers only; Kotlin is a pretend runner.
@Tags(['autoread'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/background/arrival_gate.dart';
import 'package:mmogo/autoread/background/parse_entry.dart';
import 'package:mmogo/autoread/data/pending_items_store.dart';
import 'package:mmogo/autoread/history/fake_history_reader.dart';
import 'package:mmogo/autoread/history/rule_labeler.dart';
import 'package:mmogo/autoread/rules/fake_rule_store.dart';
import 'package:mmogo/autoread/rules/fake_undone_codes.dart';
import 'package:mmogo/autoread/rules/rule_model.dart';
import 'package:mmogo/domain/parsing/sms_parser.dart';
import 'package:mmogo/domain/parsing/parse_result.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/parsing/sample_messages.dart';

const _id = 'a1b2c3d4e5f60718293a4b5c6d7e8f90';
const _channel = MethodChannel(kBackgroundChannel);
const _phone = '0712345678'; // the invented phone in kSampleSendMoney
final _at = DateTime(2026, 11, 30);

// A Pochi-style text (name only, no phone, no account): invented code, name and link.
const _pochi = 'ZZQ1A2B3C4 Confirmed. Ksh100.00 sent to FAKENAME  TESTPERSON on 28/11/26 at 7:55 PM. '
    'New M-PESA balance is Ksh316.26. Transaction cost, Ksh0.00. Amount you can transact '
    'within the day is 499,585.00. See all your balances now https://example.invalid/abc12';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Map<Object?, Object?> done;
  late int acks;
  late int peeks;
  late String held;

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'peekHeld':
        peeks++;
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
    peeks = 0;
    held = kSampleSendMoney;
    messenger.setMockMethodCallHandler(_channel, handle);
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  RuleLabeler labeler(FakeRuleStore rules, {bool details = true, bool paused = false}) => RuleLabeler(
        rules: rules,
        history: FakeHistoryReader(history: {'SM.$_phone': [4, 3]}),
        recordReceiverDetails: () async => details,
        paused: () async => paused,
        live: true,
      );

  Future<FakeRuleStore> rulesWith(RuleLevel level, {int? categoryId}) async {
    final rules = FakeRuleStore();
    // Another person on Ask first keeps Kotlin's cheap gate on in every case below.
    await rules.setLevel(ReceiverType.sendMoney, '0799000111', name: 'Other', level: RuleLevel.askFirst, categoryId: 2, at: _at);
    if (level != RuleLevel.suggested || categoryId != null) {
      await rules.setLevel(ReceiverType.sendMoney, _phone, name: 'Jane', level: level, categoryId: categoryId, at: _at);
    }
    return rules;
  }

  Future<void> arrive(RuleLabeler? lab, {FakeUndoneCodes? undone}) =>
      runBackgroundEntry([_id, kArrivalArg], channel: _channel, labeler: lab, undone: undone);

  void expectSuggested() {
    expect(done['outcome'], kBgSuggested);
    expect(done['waiting'], 0);
    expect(done.keys.toSet(), {'outcome', 'waiting'});
    expect(acks, 0, reason: 'the message stays held');
  }

  group('arrival: store nothing, Tap Parse', () {
    test('no rule for this person (a new person; another person has a rule)', () async {
      await arrive(labeler(await rulesWith(RuleLevel.suggested)));
      expectSuggested();
      expect(await storedCount(), 0);
    });

    test('Suggested person', () async {
      final rules = await rulesWith(RuleLevel.suggested);
      await rules.setLevel(ReceiverType.sendMoney, _phone, name: 'Jane', level: RuleLevel.suggested, at: _at);
      await arrive(labeler(rules));
      expectSuggested();
      expect(await storedCount(), 0);
    });

    test('no rules at all (no labeller)', () async {
      await arrive(null);
      expectSuggested();
      expect(await storedCount(), 0);
    });

    test('"Record receiver details" off: no person key, even for an Ask first person', () async {
      await arrive(labeler(await rulesWith(RuleLevel.askFirst, categoryId: 7), details: false));
      expectSuggested();
      expect(await storedCount(), 0);
    });

    test('unreadable text', () async {
      held = 'XY12AB34CD Confirmed. Something we cannot read at all.';
      await arrive(labeler(await rulesWith(RuleLevel.askFirst, categoryId: 7)));
      expectSuggested();
      expect(await storedCount(), 0);
    });

    test('Pochi (name only) with no rule for that NAME (0.2.3: Pochi has rules now, keyed by name)', () async {
      held = _pochi;
      expect(SmsParser.parse(_pochi), isA<ParseSuccess>(), reason: 'F3 reads it as Pochi');
      await arrive(labeler(await rulesWith(RuleLevel.askFirst, categoryId: 7)));
      expectSuggested();
      expect(await storedCount(), 0);
    });

    test('airtime', () async {
      held = kSampleAirtime;
      await arrive(labeler(await rulesWith(RuleLevel.askFirst, categoryId: 7)));
      expectSuggested();
      expect(await storedCount(), 0);
    });

    test('withdrawal', () async {
      held = kSampleWithdrawal;
      await arrive(labeler(await rulesWith(RuleLevel.askFirst, categoryId: 7)));
      expectSuggested();
      expect(await storedCount(), 0);
    });
  });

  group('arrival: the normal parse, store and ack', () {
    test('Ask first person: parsed, acked, the question category goes back', () async {
      await arrive(labeler(await rulesWith(RuleLevel.askFirst, categoryId: 7)));
      expect(done['outcome'], kBgParsed);
      expect(done['askCategoryId'], 7);
      expect(acks, 1);
      expect(await storedCount(), 1);
    });

    test('Ask first person with no category and no history: parsed, no question category', () async {
      final rules = await rulesWith(RuleLevel.askFirst);
      await runBackgroundEntry([_id, kArrivalArg],
          channel: _channel, labeler: RuleLabeler(rules: rules, history: FakeHistoryReader(), live: true));
      expect(done['outcome'], kBgParsed);
      expect(done.containsKey('askCategoryId'), isFalse);
      expect(await storedCount(), 1);
    });

    test('Auto-record person, live: parsed and acked (Kotlin decides the record again)', () async {
      await arrive(labeler(await rulesWith(RuleLevel.autoRecord, categoryId: 7)));
      expect(done['outcome'], kBgParsed);
      expect(acks, 1);
      expect(await storedCount(), 1);
    });

    test('Auto-record person, paused: still parsed on arrival, and asks', () async {
      await arrive(labeler(await rulesWith(RuleLevel.autoRecord, categoryId: 7), paused: true));
      expect(done['outcome'], kBgParsed);
      expect(done['askCategoryId'], 7);
      expect(await storedCount(), 1);
    });

    test('a code the user just undid: the normal path drops it as a duplicate (no question)', () async {
      final undone = FakeUndoneCodes();
      await undone.add('QWE1R2T3Y4', now: DateTime.now());
      await arrive(labeler(await rulesWith(RuleLevel.suggested)), undone: undone);
      expect(done['outcome'], kBgDuplicate);
      expect(done.containsKey('askCategoryId'), isFalse);
      expect(await storedCount(), 0);
    });
  });

  test('without the arrival argument (a Parse tap) a Suggested person is parsed exactly as before', () async {
    await runBackgroundEntry([_id], channel: _channel, labeler: labeler(await rulesWith(RuleLevel.suggested)));
    expect(done['outcome'], kBgParsed);
    expect(acks, 1);
    expect(await storedCount(), 1);
  });

  test('the peek reads the held text once and never writes', () async {
    await arrive(labeler(await rulesWith(RuleLevel.suggested)));
    expect(peeks, 1);
    expect(await storedCount(), 0);
  });

  group('levelOnly', () {
    test('reads the stored level only, never history', () async {
      final rules = await rulesWith(RuleLevel.autoRecord, categoryId: 7);
      final lab = RuleLabeler(rules: rules, history: FakeHistoryReader(unavailable: true), live: true);
      final fields = (SmsParser.parse(kSampleSendMoney) as ParseSuccess).fields;
      expect(await lab.levelOnly(fields), RuleLevel.autoRecord);
      expect(parsesOnArrival(RuleLevel.autoRecord), isTrue);
      expect(parsesOnArrival(RuleLevel.askFirst), isTrue);
      expect(parsesOnArrival(RuleLevel.suggested), isFalse);
      expect(parsesOnArrival(null), isFalse);
    });

    test('no rule, details off, and a kind with no rules answer null', () async {
      final rules = await rulesWith(RuleLevel.suggested);
      final lab = RuleLabeler(rules: rules, history: FakeHistoryReader(), live: true);
      expect(await lab.levelOnly((SmsParser.parse(kSampleSendMoney) as ParseSuccess).fields), isNull);
      expect(await lab.levelOnly((SmsParser.parse(kSampleAirtime) as ParseSuccess).fields), isNull);
      final off = RuleLabeler(rules: await rulesWith(RuleLevel.askFirst, categoryId: 7), history: FakeHistoryReader(),
          recordReceiverDetails: () async => false);
      expect(await off.levelOnly((SmsParser.parse(kSampleSendMoney) as ParseSuccess).fields), isNull);
    });
  });
}
