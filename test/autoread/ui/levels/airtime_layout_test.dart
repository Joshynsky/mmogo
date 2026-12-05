// 0.2.3 item 7 (airtime layout, PM signed the mock 02-12-2026): the main page has no airtime switches; a SET kind is a
// row inside the Auto-record group (after the people, counted with them); nothing set = no row and a one-line hint;
// the airtime rule sheet greys Suggest and Ask first, has Auto-record only, a fixed (locked) category and no limit
// field, "Turn off Auto-record" when set (no confirm); Pause all Auto-record marks the rows. Also: Paybill may now
// hold Auto-record (PM 01-12). Fakes and invented names only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/logic/airtime_auto.dart';
import 'package:mmogo/autoread/rules/rule_model.dart';
import 'package:mmogo/autoread/ui/levels/airtime_kinds.dart';
import 'package:mmogo/autoread/ui/levels/airtime_rule_sheet.dart';
import 'package:mmogo/autoread/ui/levels/hard_rule_copy.dart';
import 'package:mmogo/autoread/ui/levels/hard_rule_ports.dart';
import 'package:mmogo/autoread/ui/levels/hard_rule_slots.dart';
import 'package:mmogo/autoread/ui/levels/levels_tab.dart';
import 'package:mmogo/autoread/ui/levels/person_sheet_rules.dart';
import 'package:mmogo/autoread/ui/levels/levels_person_row.dart';
import 'package:mmogo/ui/shell/app_messenger.dart' show appNavigatorKey;
import 'package:mmogo/ui/theme/app_palette_scope.dart';

import '../../../support/hard_rule_fakes.dart';
import '../../../support/redesign_fakes.dart';

const _tim = '0722123555';

class _Rig {
  _Rig({bool myself = false, bool other = false}) {
    air = AirtimeAutoController(
      onSwitch: (v) async => air.setOn(v),
      onSwitchOther: (v) async => air.setOnOther(v),
      onUndo: (_) async {},
    );
    air.setOn(myself);
    air.setOnOther(other);
  }
  late final AirtimeAutoController air;
  final pause = FakeHardRulePausePort();
}

Future<_Rig> _pump(WidgetTester t, _Rig r, {bool withTim = true, bool setUp = true, double scale = 1}) async {
  t.view.physicalSize = const Size(390, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final store = await hardTestStore([
    if (withTim) hardTestRule(_tim, name: 'Tim', level: RuleLevel.autoRecord, categoryId: 1),
  ]);
  final deps = redesignTestDeps(
    store: store,
    pause: r.pause,
    setup: setUp ? FakeSetupRecipientsSource([]) : null,
  );
  await t.pumpWidget(AppPaletteScope(
    controller: AppPaletteController('ocean', 'light'),
    child: MaterialApp(
      navigatorKey: appNavigatorKey,
      home: Builder(
        builder: (c) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: LevelsTab(controller: r.air, deps: deps, detailsOn: () async => true, slots: hardRuleSlotsFor(deps))),
        ),
      ),
    ),
  ));
  await t.pumpAndSettle();
  return r;
}

Future<void> _openSheet(WidgetTester t, AirtimeAutoController air, AirtimeKind k) async {
  t.view.physicalSize = const Size(390, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(AppPaletteScope(
    controller: AppPaletteController('ocean', 'light'),
    child: MaterialApp(
      navigatorKey: appNavigatorKey,
      home: Builder(
        builder: (c) => Scaffold(
          body: TextButton(key: const Key('open'), onPressed: () => showAirtimeRuleSheet(c, air, k), child: const Text('open')),
        ),
      ),
    ),
  ));
  await t.tap(find.byKey(const Key('open')));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => debugAutoRecordUiOverride = true);
  tearDown(() => debugAutoRecordUiOverride = null);

  group('main page', () {
    testWidgets('nothing set: no airtime row, no switches, one hint line', (t) async {
      await _pump(t, _Rig());
      for (final k in ['airtimeRow.myself', 'airtimeRow.other', 'autoRecordMyself', 'autoRecordOther', 'levelsAirtimeHeader']) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
      expect(find.text(kAirtimeMainHint), findsOneWidget);
    });

    testWidgets('no Set up on the page (no Set up slot): no hint either, as there is nowhere to send the person', (t) async {
      await _pump(t, _Rig(), setUp: false);
      expect(find.text(kAirtimeMainHint), findsNothing);
    });

    testWidgets('For myself set: one row after the people inside Auto-record; the hint is gone; the count includes it', (t) async {
      await _pump(t, _Rig(myself: true));
      expect(find.byKey(const Key('airtimeRow.myself')), findsOneWidget);
      expect(find.byKey(const Key('airtimeRow.other')), findsNothing);
      expect(find.text(kAirtimeMainHint), findsNothing);
      // Tim (a person) is above the airtime row; the group counts 2 (Tim + the row).
      expect(t.getTopLeft(find.byKey(Key('levelRow.SM.$_tim'))).dy, lessThan(t.getTopLeft(find.byKey(const Key('airtimeRow.myself'))).dy));
      expect(find.descendant(of: find.byKey(const Key('levelGroup.autoRecord')), matching: find.text('2')), findsOneWidget);
      expect(find.text(kAirtimeRowLine), findsOneWidget);
      expect(find.text('For myself'), findsOneWidget);
    });

    testWidgets('both set: both rows, count 3', (t) async {
      await _pump(t, _Rig(myself: true, other: true));
      expect(find.byKey(const Key('airtimeRow.myself')), findsOneWidget);
      expect(find.byKey(const Key('airtimeRow.other')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('levelGroup.autoRecord')), matching: find.text('3')), findsOneWidget);
    });

    testWidgets('only airtime set (nobody else): the Auto-record group is drawn and open; no "Nobody set up yet"', (t) async {
      await _pump(t, _Rig(other: true), withTim: false);
      expect(find.byKey(const Key('airtimeRow.other')), findsOneWidget);
      expect(find.byKey(const Key('levelsEmpty')), findsNothing);
    });

    testWidgets('Pause all Auto-record also pauses airtime: the row says Paused: asking first (PM Q1)', (t) async {
      final r = _Rig(myself: true);
      await _pump(t, r);
      expect(find.text(kAirtimeRowLine), findsOneWidget);
      await r.pause.setPaused(true);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('airtimeRowPaused')), findsOneWidget);
      expect(find.text(kHardRowPaused), findsWidgets);
      expect(find.text(kAirtimeRowLine), findsNothing);
      expect(r.air.on, isTrue); // the switch itself is kept
    });

    testWidgets('a row opens the rule sheet; tapping a set row at 200% text does not overflow', (t) async {
      final r = await _pump(t, _Rig(myself: true, other: true), scale: 2);
      await t.ensureVisible(find.byKey(const Key('airtimeRow.other')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('airtimeRow.other')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('airtimeRuleSheet')), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(r.air.onOther, isTrue);
    });
  });

  group('airtime rule sheet', () {
    testWidgets('not set: Suggest and Ask first greyed with the reason; Save is off until Auto-record is ticked', (t) async {
      final r = _Rig();
      final sem = t.ensureSemantics();
      await _openSheet(t, r.air, AirtimeKind.myself);
      expect(find.text('For myself'), findsWidgets);
      expect(find.text(kAirtimeOnlyAuto), findsOneWidget);
      for (final k in ['levelChoicesuggested', 'levelChoiceaskFirst']) {
        final n = t.getSemantics(find.byKey(Key(k)));
        expect(n.flagsCollection.isEnabled.name, 'isFalse', reason: k);
        expect(n.label, contains(kAirtimeOnlyAuto), reason: k);
        await t.tap(find.byKey(Key(k)), warnIfMissed: false);
        await t.pump();
      }
      expect(t.widget<FilledButton>(find.byKey(const Key('airtimeSheetSave'))).onPressed, isNull);
      expect(find.byKey(const Key('airtimeSheetTurnOff')), findsNothing);
      expect(find.text('✓ $kHardLevelAutoRecord'), findsNothing);
      await t.tap(find.byKey(const Key('levelChoiceautoRecord')));
      await t.pumpAndSettle();
      expect(find.textContaining('✓'), findsOneWidget);
      expect(t.widget<FilledButton>(find.byKey(const Key('airtimeSheetSave'))).onPressed, isNotNull);
      await t.tap(find.byKey(const Key('airtimeSheetSave')));
      await t.pumpAndSettle();
      expect(r.air.on, isTrue);
      expect(r.air.onOther, isFalse);
      expect(find.byKey(const Key('airtimeRuleSheet')), findsNothing);
      sem.dispose();
    });

    testWidgets('the category is fixed and locked; there is no limit field and no category picker', (t) async {
      await _openSheet(t, _Rig().air, AirtimeKind.other);
      expect(find.byKey(const Key('airtimeFixedCategory')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('airtimeFixedCategory')), matching: find.text(AirtimeKind.other.categoryName)), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(find.text(kAirtimeCategoryFixed), findsOneWidget);
      expect(find.byType(TextField), findsNothing); // no "Ask first above Ksh"
      expect(find.byKey(const Key('levelCategoryRow')), findsNothing);
      expect(find.byKey(const Key('personChooseCategory')), findsNothing);
    });

    testWidgets('set: Turn off Auto-record switches it off with no confirm, closes the sheet', (t) async {
      final r = _Rig(myself: true);
      await _openSheet(t, r.air, AirtimeKind.myself);
      expect(find.byKey(const Key('airtimeSheetTurnOff')), findsOneWidget);
      expect(find.textContaining('✓'), findsOneWidget); // Auto-record is shown as chosen
      await t.tap(find.byKey(const Key('airtimeSheetTurnOff')));
      await t.pumpAndSettle();
      expect(r.air.on, isFalse);
      expect(find.byKey(const Key('airtimeRuleSheet')), findsNothing);
      expect(find.byType(AlertDialog), findsNothing); // no "Are you sure?" (PM Q5)
    });

    testWidgets('set: Save only closes (nothing changes)', (t) async {
      final r = _Rig(other: true);
      await _openSheet(t, r.air, AirtimeKind.other);
      await t.tap(find.byKey(const Key('airtimeSheetSave')));
      await t.pumpAndSettle();
      expect(r.air.onOther, isTrue);
      expect(find.byKey(const Key('airtimeRuleSheet')), findsNothing);
    });

    testWidgets('a switch that fails keeps the sheet open and the state as it was', (t) async {
      final c = AirtimeAutoController(onSwitch: (_) async => throw StateError('prefs'), onUndo: (_) async {});
      await _openSheet(t, c, AirtimeKind.myself);
      await t.tap(find.byKey(const Key('levelChoiceautoRecord')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('airtimeSheetSave')));
      await t.pumpAndSettle();
      expect(c.on, isFalse);
      expect(find.byKey(const Key('airtimeRuleSheet')), findsOneWidget);
    });

    testWidgets('200% text: the buttons stack and nothing overflows', (t) async {
      t.view.physicalSize = const Size(390, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = _Rig(myself: true);
      await t.pumpWidget(AppPaletteScope(
        controller: AppPaletteController('ocean', 'light'),
        child: MaterialApp(
          home: Builder(
            builder: (c) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(2)),
              child: Scaffold(body: AirtimeRuleSheet(controller: r.air, kind: AirtimeKind.myself)),
            ),
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('airtimeSheetTurnOff')), findsOneWidget);
    });
  });

  group('Paybill hard rule (0.2.3 item 7)', () {
    test('Paybill may now hold Auto-record like the other kinds', () {
      for (final t in ReceiverType.values) {
        expect(canHoldAutoRecord(t), isTrue, reason: t.name);
      }
    });

    test('a stored Paybill Auto-record opens the person sheet on Auto-record (not forced back to Ask first)', () {
      const p = LevelPerson(type: ReceiverType.payBill, key: 'KPLC#1', name: 'KPLC', level: RuleLevel.autoRecord, categoryId: 2);
      expect(personSheetStartLevel(p), RuleLevel.autoRecord);
    });
  });
}
