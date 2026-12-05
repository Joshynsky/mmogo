// 0.2.3 six-tap defect: a Yes waits in the repository queue; the row must show it registered and ignore
// repeat taps (one call, Yes stays Yes, other buttons off), then come back if the save failed. Invented data.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/model/waiting_item.dart';
import 'package:mmogo/autoread/ui/notifications/ask_first_row.dart';
import 'package:mmogo/autoread/ui/notifications/notifications_rule_copy.dart';
import 'package:mmogo/ui/shell/app_messenger.dart';
import 'package:mmogo/ui/theme/app_palette_scope.dart';

import '../../../support/news_fakes.dart';
import '../../../support/waiting_fakes.dart';

Future<void> _pump(WidgetTester t, FutureOr<void> Function() onYes, {void Function()? onLater, void Function()? onChange}) async {
  t.view.physicalSize = const Size(390, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final at = kFakeNow.subtract(const Duration(minutes: 20));
  final item = WaitingItem(id: heldIdFor(1), kind: WaitingKind.waitingCategory, heldAt: at, parsed: sampleFields(0, at));
  await t.pumpWidget(AppPaletteScope(
    controller: AppPaletteController('ocean', 'light'),
    child: MaterialApp(
      navigatorKey: appNavigatorKey,
      home: Scaffold(
        body: AskFirstRow(
          item: item,
          now: kFakeNow,
          categoryName: 'Family & friends',
          onChange: onChange ?? () {},
          onLater: onLater ?? () {},
          onYes: onYes,
        ),
      ),
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Yes tapped three times while the save waits: one call, Yes stays Yes, Not now off', (t) async {
    final gate = Completer<void>();
    var yes = 0, later = 0;
    await _pump(t, () {
      yes++;
      return gate.future;
    }, onLater: () => later++);
    for (var i = 0; i < 3; i++) {
      await t.tap(find.byKey(const Key('ask-first-yes')));
      await t.pump();
    }
    expect(yes, 1);
    expect(find.text(kAskFirstYes), findsOneWidget);
    await t.tap(find.byKey(const Key('ask-first-later')));
    await t.pump();
    expect(later, 0);
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text(kAskFirstYes), findsOneWidget); // back to normal (the real row is removed by the list)
  });

  testWidgets('a failed save gives the Yes button back', (t) async {
    var yes = 0;
    await _pump(t, () async {
      yes++;
      throw StateError('boom');
    });
    await t.tap(find.byKey(const Key('ask-first-yes')));
    await t.pumpAndSettle();
    expect(find.text(kAskFirstYes), findsOneWidget);
    await t.tap(find.byKey(const Key('ask-first-yes')));
    await t.pumpAndSettle();
    expect(yes, 2);
  });
}
