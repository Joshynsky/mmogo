// F7 (0.2.3): the compact edit sheet and its Rule button. Invented data only.
// - Rule shows only for Send Money, Paybill, Buy Goods, Pochi (a Fuliza-paid Send Money too), only while
//   Record receiver details is on, only with a person key and only when the rules are wired in.
// - Rule opens the person sheet over the edit sheet; Back keeps the unsaved edits; the "future payments"
//   line shows only when opened from Edit.
// - Layout: Category | Change | Rule on one line (wraps with the chip alone on line 1 at 130% text), pinned
//   Cancel / Save footer at 130% text, no overflow at 360 wide, locked rows are not tappable.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/rules/rule_model.dart';
import 'package:mmogo/autoread/ui/levels/hard_rule_copy.dart';
import 'package:mmogo/autoread/ui/levels/hard_rule_ports.dart';
import 'package:mmogo/autoread/ui/levels/level_sheet_open.dart';
import 'package:mmogo/autoread/ui/levels/levels_deps.dart';
import 'package:mmogo/data/db/analytics_dao.dart';
import 'package:mmogo/ui/screens/analytics/edit_lock_parts.dart';
import 'package:mmogo/ui/screens/analytics/edit_rule.dart';
import 'package:mmogo/ui/screens/analytics/edit_sheet.dart';
import 'package:mmogo/ui/theme/app_colors.dart';
import 'package:mmogo/ui/theme/app_palette_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/fake_analytics_db.dart';
import '../../../support/hard_rule_fakes.dart';

AnalyticsTransactionRow _row(
  String type, {
  String? phone,
  String? label = 'MARY WANJIKU',
  String category = 'Family/Friends',
  bool fromMessage = true,
}) => AnalyticsTransactionRow(
  id: 7,
  displayCode: 'QDMFL00002',
  sourceType: type,
  amountCents: 40000,
  counterpartyLabel: type == 'CASH' ? null : label,
  counterpartyPhone: type == 'SEND_MONEY' ? phone : null,
  paybillAccountNumber: type == 'PAYBILL' ? '5566' : null,
  classificationId: 1,
  classificationName: category,
  occurredAt: DateTime(2026, 11, 1, 15, 20),
  transactionCostCents: type == 'CASH' ? null : 700,
  fromMessage: fromMessage,
);

Object? _result;

Future<void> _open(
  WidgetTester t,
  AnalyticsTransactionRow row, {
  double scale = 1.0,
  Size size = const Size(390, 900),
  LevelsDeps? levels,
  bool lock = false,
  FulizaPaidInfo? paid,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  _result = null;
  await t.pumpWidget(
    AppPaletteScope(
      controller: AppPaletteController('ocean', 'light'),
      child: MaterialApp(
        // The scale goes above the Navigator, so the bottom sheets (their own routes) see it too.
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(
            ctx,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                _result = await showModalBottomSheet<Object>(
                  context: ctx,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => AnalyticsEditSheet(
                    db: FakeAnalyticsDb(const []),
                    tx: row,
                    palette: AppPalette.light,
                    lockMessageFields: lock,
                    fulizaPaid: paid,
                    ruleHook: levels == null
                        ? const EditRuleHook()
                        : EditRuleHook(
                            deps: levels,
                            pochiPerson: (_) async => true,
                          ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

void main() {
  late LevelsDeps deps;
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'capture_identity_preference': true,
    });
    deps = hardTestDeps();
    debugAutoRecordUiOverride = true;
  });
  tearDown(() => debugAutoRecordUiOverride = null);

  const rule = Key('editRuleButton');

  group('Rule button: who gets it', () {
    final shown = <String, AnalyticsTransactionRow>{
      'Send Money': _row('SEND_MONEY', phone: '0722000555'),
      'Paybill': _row('PAYBILL'),
      'Buy Goods': _row('BUY_GOODS'),
      'Pochi': _row('POCHI_LA_BIASHARA'),
    };
    for (final e in shown.entries) {
      testWidgets('${e.key}: plain "Rule" button, 44 dp high', (t) async {
        await _open(t, e.value, levels: deps);
        expect(find.byKey(rule), findsOneWidget);
        expect(
          find.descendant(of: find.byKey(rule), matching: find.text('Rule')),
          findsOneWidget,
        );
        expect(t.getSize(find.byKey(rule)).height, greaterThanOrEqualTo(44));
      });
    }

    for (final type in ['CASH', 'AGENT_WITHDRAWAL', 'AIRTIME']) {
      testWidgets('$type: no Rule button', (t) async {
        await _open(t, _row(type), levels: deps);
        expect(find.byKey(rule), findsNothing);
      });
    }

    testWidgets('a Send Money row that Fuliza helped pay for has Rule', (
      t,
    ) async {
      await _open(
        t,
        _row('SEND_MONEY', phone: '0722000555'),
        levels: deps,
        paid: const FulizaPaidInfo(drawCents: 10000),
      );
      expect(find.byKey(const Key('editFulizaBlock')), findsOneWidget);
      expect(find.byKey(rule), findsOneWidget);
    });

    testWidgets(
      'Record receiver details off: no Rule button (hidden, not greyed)',
      (t) async {
        SharedPreferences.setMockInitialValues({
          'capture_identity_preference': false,
        });
        await _open(t, _row('SEND_MONEY', phone: '0722000555'), levels: deps);
        expect(find.byKey(rule), findsNothing);
        expect(
          find.byKey(const Key('editChooseClassificationButton')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'no person key (a Send Money row with no phone): no Rule button',
      (t) async {
        await _open(t, _row('SEND_MONEY'), levels: deps);
        expect(find.byKey(rule), findsNothing);
      },
    );

    testWidgets(
      'no rules wired in (LevelsDeps.instance is null): no Rule button',
      (t) async {
        LevelsDeps.instance = null;
        await _open(t, _row('SEND_MONEY', phone: '0722000555'));
        expect(find.byKey(rule), findsNothing);
      },
    );
  });

  group('Rule opens the person sheet', () {
    testWidgets(
      'opens at 88%, shows the "future payments" line, Back keeps the unsaved edits',
      (t) async {
        await _open(
          t,
          _row('SEND_MONEY', phone: '0722000555'),
          levels: deps,
          size: const Size(390, 1000),
        );
        await t.enterText(
          find.byKey(const Key('editLabelField')),
          'TYPED BUT NOT SAVED',
        );
        await t.tap(find.byKey(rule));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('personSheet')), findsOneWidget);
        expect(
          t.getSize(find.byKey(const Key('personSheet'))).height,
          closeTo(1000 * 0.88, 1),
        );
        final line = find.byKey(const Key('personFromEditLine'));
        expect(line, findsOneWidget);
        // The rule sheet reads the SAVED person, not the typed name (the line says so).
        expect(find.text(hardAppliesToFuture('MARY WANJIKU')), findsOneWidget);
        expect(
          find.text(
            "Applies to MARY WANJIKU's future payments, not this entry.",
          ),
          findsOneWidget,
        );
        await t.tap(find.byKey(const Key('personBack')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('personSheet')), findsNothing);
        expect(
          find.byKey(const Key('editSaveButton')),
          findsOneWidget,
          reason: 'the edit sheet is still open',
        );
        expect(
          t
              .widget<TextField>(find.byKey(const Key('editLabelField')))
              .controller!
              .text,
          'TYPED BUT NOT SAVED',
        );
        expect(_result, isNull, reason: 'nothing was saved by going back');
      },
    );

    testWidgets('the line shows ONLY when opened from Edit', (t) async {
      t.view.physicalSize = const Size(390, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        AppPaletteScope(
          controller: AppPaletteController('ocean', 'light'),
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (c) => TextButton(
                  key: const Key('plainOpen'),
                  onPressed: () => openLevelSheetFor(
                    c,
                    deps,
                    ReceiverType.sendMoney,
                    '0722000555',
                    'Mary W',
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('plainOpen')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('personSheet')), findsOneWidget);
      expect(find.byKey(const Key('personFromEditLine')), findsNothing);
    });
  });

  group('layout', () {
    testWidgets(
      '100% text, 360 wide: chip, Change and Rule share one line; no overflow',
      (t) async {
        await _open(
          t,
          _row('SEND_MONEY', phone: '0722000555', category: 'Family/Friends'),
          levels: deps,
          size: const Size(360, 900),
        );
        expect(t.takeException(), isNull);
        final chip = t.getRect(
          find.byKey(const Key('editClassificationChosen')),
        );
        final change = t.getRect(
          find.byKey(const Key('editChooseClassificationButton')),
        );
        final r = t.getRect(find.byKey(rule));
        expect((change.center.dy - chip.center.dy).abs(), lessThan(8));
        expect((r.center.dy - chip.center.dy).abs(), lessThan(8));
        expect(r.right, lessThanOrEqualTo(360));
      },
    );

    testWidgets(
      'a very long category name: the chip shortens, Rule stays on the line',
      (t) async {
        await _open(
          t,
          _row(
            'SEND_MONEY',
            phone: '0722000555',
            category: 'A very long made-up category name for the chip',
          ),
          levels: deps,
          size: const Size(360, 900),
        );
        expect(t.takeException(), isNull);
        final chip = t.getRect(
          find.byKey(const Key('editClassificationChosen')),
        );
        final r = t.getRect(find.byKey(rule));
        expect((r.center.dy - chip.center.dy).abs(), lessThan(8));
      },
    );

    testWidgets(
      '130% text, 360 wide: chip alone on line 1, Change + Rule on line 2; no overflow',
      (t) async {
        await _open(
          t,
          _row('SEND_MONEY', phone: '0722000555'),
          levels: deps,
          size: const Size(360, 900),
          scale: 1.3,
        );
        expect(t.takeException(), isNull);
        final chip = t.getRect(
          find.byKey(const Key('editClassificationChosen')),
        );
        final change = t.getRect(
          find.byKey(const Key('editChooseClassificationButton')),
        );
        final r = t.getRect(find.byKey(rule));
        expect(change.top, greaterThanOrEqualTo(chip.bottom - 1));
        expect((r.center.dy - change.center.dy).abs(), lessThan(4));
        expect(t.getSize(find.byKey(rule)).height, greaterThanOrEqualTo(44));
      },
    );

    testWidgets(
      '130% text on a short phone: Cancel and Save stay on screen while the body scrolls',
      (t) async {
        await _open(
          t,
          _row('SEND_MONEY', phone: '0722000555'),
          levels: deps,
          size: const Size(360, 560),
          scale: 1.3,
          paid: const FulizaPaidInfo(drawCents: 10000),
          lock: true,
        );
        expect(t.takeException(), isNull);
        for (final k in ['editSaveButton', 'editCancelButton']) {
          final rect = t.getRect(find.byKey(Key(k)));
          expect(rect.bottom, lessThanOrEqualTo(560), reason: k);
          expect(rect.height, greaterThanOrEqualTo(44), reason: k);
        }
        // The footer does not move when the body is scrolled.
        final before = t.getTopLeft(find.byKey(const Key('editSaveButton')));
        await t.drag(
          find.byKey(const Key('editSheetBody')),
          const Offset(0, -300),
        );
        await t.pump();
        expect(t.getTopLeft(find.byKey(const Key('editSaveButton'))), before);
      },
    );

    testWidgets('the type word and the code copy icon are 44 dp buttons', (
      t,
    ) async {
      await _open(t, _row('SEND_MONEY', phone: '0722000555'), levels: deps);
      expect(
        t.getSize(find.byKey(const Key('editTypeLabel'))).height,
        greaterThanOrEqualTo(44),
      );
      expect(
        t.getSize(find.byKey(const Key('copy-transaction code'))).height,
        greaterThanOrEqualTo(44),
      );
      expect(find.text('QDMFL00002'), findsOneWidget);
    });
  });

  group('rows', () {
    testWidgets(
      'locked rows (padlock) are not tappable: no field, no keyboard focus, no picker',
      (t) async {
        await _open(t, _row('SEND_MONEY', phone: '0722000555'), lock: true);
        for (final k in [
          'editAmountLocked',
          'editDateLockedRow',
          'editPhoneLocked',
          'editCostLocked',
        ]) {
          await t.tap(find.byKey(Key(k)));
          await t.pump();
        }
        expect(
          FocusManager.instance.primaryFocus?.context?.widget,
          isNot(isA<EditableText>()),
        );
        expect(find.byType(DatePickerDialog), findsNothing);
        // Only the name row is a field.
        expect(find.byType(TextField), findsOneWidget);
        expect(find.byKey(const Key('editLabelField')), findsOneWidget);
      },
    );

    testWidgets(
      'an editable row opens in place: tapping the row focuses its field',
      (t) async {
        await _open(t, _row('SEND_MONEY', phone: '0722000555'));
        await t.tap(find.text('Receiver name'));
        await t.pump();
        expect(
          t
              .widget<TextField>(find.byKey(const Key('editLabelField')))
              .focusNode!
              .hasFocus,
          isTrue,
        );
      },
    );
  });
}
