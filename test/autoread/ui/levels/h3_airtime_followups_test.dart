@Tags(['autoread'])
library;

// 0.2.3 H3 (items b to f): the Paybill confirm words (Paybill only, business name only), the main-page airtime hint, the stale
// "airtime switches" words gone from search / help / Forget all notes, airtime rows without a count, Resume runs one ingest,
// and the Kotlin source pins of the airtime alert wiring. Invented data only.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/ui/auto_record_copy.dart';
import 'package:mmogo/autoread/ui/levels/airtime_kinds.dart';
import 'package:mmogo/autoread/ui/levels/hard_rule_confirm_dialog.dart';
import 'package:mmogo/autoread/ui/levels/hard_rule_copy.dart';
import 'package:mmogo/autoread/ui/levels/hard_rule_ports.dart';
import 'package:mmogo/autoread/ui/levels/levels_copy.dart';
import 'package:mmogo/autoread/ui/levels/levels_help.dart';
import 'package:mmogo/autoread/rules/prefs_hard_rule_pause.dart';
import 'package:mmogo/ui/copy/settings_copy.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _open(WidgetTester t, {required String name, required bool paybill, int? ceilingCents}) async {
  t.view.physicalSize = const Size(390, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (c) => TextButton(
          key: const Key('open'),
          onPressed: () => showHardRuleConfirm(c, name: name, category: 'Utilities', ceilingCents: ceilingCents, paybill: paybill),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await t.tap(find.byKey(const Key('open')));
  await t.pumpAndSettle();
}

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  group('Paybill confirm words', () {
    testWidgets('Paybill: the business, "for this account", other accounts not affected; no account number', (t) async {
      await _open(t, name: 'KPLC PREPAID#14400123', paybill: true); // a name that fell back to the rule key
      expect(_text(t, 'hardConfirmTitle'), 'Auto-record payments to KPLC PREPAID for this account?');
      expect(_text(t, 'hardConfirmBody'),
          'From now on mmogo records payments to KPLC PREPAID for this account as Utilities without asking. '
          'Other accounts at KPLC PREPAID are not affected. You can Undo any of them.');
      expect(find.textContaining('14400123'), findsNothing);
      expect(find.textContaining('#'), findsNothing);
    });

    testWidgets('Paybill with a limit keeps the limit sentence and the account sentence', (t) async {
      await _open(t, name: 'KPLC Prepaid', paybill: true, ceilingCents: 200000);
      expect(_text(t, 'hardConfirmBody'), contains('up to Ksh 2,000'));
      expect(_text(t, 'hardConfirmBody'), contains('Above that it asks first.'));
      expect(_text(t, 'hardConfirmBody'), contains('Other accounts at KPLC Prepaid are not affected.'));
    });

    testWidgets('every other kind keeps the generic words', (t) async {
      await _open(t, name: 'Tim Otieno', paybill: false);
      expect(_text(t, 'hardConfirmTitle'), 'Auto-record Tim Otieno?');
      expect(_text(t, 'hardConfirmBody'), hardConfirmBodyNoCeiling('Tim Otieno', 'Utilities'));
      expect(find.textContaining('for this account'), findsNothing);
    });

    test('an empty business reads "this business"; an account-only name never shows the account', () {
      expect(paybillBusinessOf('#123456'), 'this business');
      expect(paybillBusinessOf('  '), 'this business');
      expect(paybillBusinessOf('NAIROBI WATER#9876'), 'NAIROBI WATER');
    });
  });

  group('words', () {
    test('main-page airtime hint is the final draft', () {
      expect(kAirtimeMainHint, 'Airtime is not set up. Tap Set up, then A, to have it recorded for you.');
    });

    test('the stale "airtime switches" words are gone from search, help and the Forget all notes', () {
      final all = [
        kAirtimeSwitchesSearchTitle,
        kAutoRecordForgetAllNote,
        kLevelsForgetAllNote,
        kLevelsHelpAirtimeIntro,
        kLevelsHelpAirtimeTap,
        ...levelsHelp().paragraphs,
      ].join('\n');
      expect(all.toLowerCase(), isNot(contains('airtime switch')));
      expect(all.toLowerCase(), isNot(contains('two switches')));
      expect(all.toLowerCase(), isNot(contains('category of the switch')));
      expect(kAirtimeSwitchesSearchTitle, contains('Set up, then A'));
      expect(kAutoRecordForgetAllNote, 'Airtime Auto-record is not affected.');
      expect(kLevelsForgetAllNote, 'Your Airtime Auto-record and levels are not affected.');
    });

    test('the Settings search entry still finds airtime and points at Set up, then A', () {
      final src = File('lib/autoread/ui/settings/settings_search_autoread_rows.dart').readAsStringSync();
      final line = src.split('\n').firstWhere((l) => l.contains("id: 'auto.airtime'"));
      expect(line, contains('kAirtimeSwitchesSearchTitle'));
      expect(line, contains("'airtime'"));
      expect(line, contains("'set up'"));
    });

    test('the airtime row words carry no payment count', () {
      expect(kAirtimeNotSetUp, 'not set up');
      expect(kAirtimeRowLine, isNot(contains(RegExp(r'\d'))));
      for (final f in ['airtime_rule_row.dart', 'airtime_setup_rows.dart', 'airtime_rule_sheet.dart']) {
        final s = File('lib/autoread/ui/levels/$f').readAsStringSync();
        expect(s, isNot(contains('paymentCount')), reason: f);
        expect(s, isNot(contains(' payments')), reason: f);
      }
    });
  });

  group('Resume triggers one ingest', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('Resume (paused off) calls onResumed once, only when stored; pausing or a failed write does not', () async {
      var calls = 0;
      final port = PrefsHardRulePausePort()..onResumed = () => calls++;
      expect(await port.setPaused(true), isTrue);
      expect(calls, 0);
      expect(await port.setPaused(false), isTrue);
      expect(calls, 1);
      final broken = PrefsHardRulePausePort(pause: _Throwing())..onResumed = () => calls++;
      expect(await broken.setPaused(false), isFalse);
      expect(calls, 1);
    });

    test('a hook that throws never breaks the switch', () async {
      final port = PrefsHardRulePausePort()..onResumed = () => throw StateError('x');
      expect(await port.setPaused(false), isTrue);
    });

    test('main.dart runs the app\'s own ingest from that hook', () {
      final src = File('lib/main.dart').readAsStringSync();
      expect(src, contains('RulesWiring.pausePort.onResumed = () => unawaited(_realWaiting?.ingest()'));
      expect(src, contains('RulesWiring.pausePort.onResumed = null;'));
    });
  });

  group('Kotlin pins (airtime alert)', () {
    const k = 'android/app/src/autoread/kotlin/app/mmogo/autoread';
    String kt(String n) => File('$k/$n').readAsStringSync().replaceAll('\r\n', '\n');

    test('a Parse that ends with airtime the app will add signals the shared line without a mark; others still need theirs', () {
      final run = kt('ParseRunner.kt');
      expect(run, contains('SharedLine.queuedSignal(ctx, job.id, requireMark = false)'));
      expect(run, contains('queuedCents != null && outcome.code == ParsePolicy.Outcome.PARSED.code'));
      final shared = kt('SharedLine.kt');
      expect(shared, contains('fun queuedSignal(ctx: Context, heldId: String, requireMark: Boolean = true)'));
      expect(shared, contains('if (requireMark && !markStored(app, heldId)) return'));
      expect(kt('AskNotifier.kt'), contains('SharedLine.queuedSignal(ctx, heldId)'));
      expect(kt('HardRuleArrival.kt'), contains('SharedLine.queuedSignal(ctx, heldId)'));
      // the signal sits after the queued alert is posted and before the broadcast hold is handed back
      expect(run.indexOf('queuedSignal(ctx, job.id, requireMark = false)'), lessThan(run.indexOf('SharedLine.takeHoldOf(job.id)')));
    });

    test('the headless writer reads the pause switch (paused airtime must not be written in the background)', () {
      final src = File('lib/autoread/line/line_writer.dart').readAsStringSync();
      expect(src, contains('readPaused: PrefsHardRulePause().isPaused'));
    });
  });
}

class _Throwing extends PrefsHardRulePause {
  @override
  Future<bool> setPaused(bool paused) async => throw StateError('prefs');
}
