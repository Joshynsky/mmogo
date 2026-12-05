@Tags(['autoread'])
library;

// 0.2.3 W2: Change category on an alert with the app CLOSED. On a cold start the waiting list comes only after the
// repository's first full look at the held messages, which can take longer than the router's lookupTimeout.
// Before W2 the router then fell back to To do with no row and lost the sheet request. Now the request is kept
// and the page opens the Categorize sheet for that item once the list names it; an item that is gone or
// unreadable still lands on To do only. Ids only; made-up data; no message content.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/autoread_feature.dart';
import 'package:mmogo/autoread/model/waiting_item.dart';
import 'package:mmogo/autoread/model/waiting_repository.dart';
import 'package:mmogo/autoread/ui/launch_router.dart';
import 'package:mmogo/autoread/ui/waiting_section.dart';
import 'package:mmogo/ui/screens/notifications/notifications_page.dart';
import 'package:mmogo/ui/shell/routes.dart';

import '../../support/news_fakes.dart';
import '../../support/waiting_fakes.dart';

/// A cold start: launched by the Change category button, read once.
class _ColdSource implements AutoReadLaunchSource, CategorizeLaunchSource {
  _ColdSource(this.launchId, {this.launchCategorize = true});
  String? launchId;
  bool launchCategorize;

  @override
  Future<String?> takeLaunchId() async {
    final id = launchId;
    launchId = null;
    return id;
  }

  @override
  Future<bool> takeLaunchCategorize() async {
    final c = launchCategorize;
    launchCategorize = false;
    return c;
  }

  @override
  Stream<String> get tapped => const Stream<String>.empty();

  @override
  Stream<String> get categorizeTapped => const Stream<String>.empty();
}

/// Like the real repository on a cold start: every watcher gets its first list only once [ready] is called (the
/// first ingest finished), then every later change.
class _LateRepo implements AutoReadWaitingRepository {
  _LateRepo(this.items);
  final List<WaitingItem> items;
  final Completer<void> _ready = Completer<void>();

  void ready() => _ready.complete();

  @override
  Stream<List<WaitingItem>> watch() {
    late StreamController<List<WaitingItem>> c;
    c = StreamController<List<WaitingItem>>(onListen: () async {
      await _ready.future;
      if (!c.isClosed) c.add(List.unmodifiable(items));
    });
    return c.stream;
  }

  @override
  Future<ParseOutcome> parse(String id) async => ParseOutcome.parsed;
  @override
  Future<void> saveCategory(String id, String categoryId) async {}
  @override
  Future<void> remove(String id) async {}
}

final DateTime _now = DateTime(2026, 12, 1, 18, 40);

WaitingItem _parsed(int n) => WaitingItem(
    id: heldIdFor(n),
    kind: WaitingKind.waitingCategory,
    heldAt: _now.subtract(const Duration(hours: 1)),
    parsed: sampleFields(n, _now));

WaitingItem _ready(int n) =>
    WaitingItem(id: heldIdFor(n), kind: WaitingKind.readyToParse, heldAt: _now.subtract(const Duration(minutes: 5)));

WaitingItem _unreadable(int n) =>
    WaitingItem(id: heldIdFor(n), kind: WaitingKind.unreadable, heldAt: _now.subtract(const Duration(minutes: 5)));

void main() {
  late List<NotificationsRouteArgs> opened;
  late List<String> sheets;

  /// Starts the app on Home, starts the router, lets the lookup time out (the list is slower than 2 s), then the
  /// list arrives. [page] = the real Notifications page behind the route (else a blank page).
  Future<void> run(WidgetTester t, _ColdSource source, _LateRepo repo, {bool page = false}) async {
    opened = [];
    sheets = [];
    final key = GlobalKey<NavigatorState>();
    final router = AutoReadLaunchRouter(source: source, navigatorKey: key, waiting: repo, now: () => _now);
    addTearDown(router.dispose);
    await t.pumpWidget(MaterialApp(
      navigatorKey: key,
      navigatorObservers: [router.observer],
      initialRoute: Routes.home,
      onGenerateRoute: (s) {
        final a = s.arguments;
        if (s.name == Routes.notifications && a is NotificationsRouteArgs) opened.add(a);
        return MaterialPageRoute<void>(
          settings: s,
          builder: (_) => page && a is NotificationsRouteArgs
              ? NotificationsPage(
                  news: FakeNotificationsRepository(const []),
                  waiting: repo,
                  clock: () => _now,
                  initialChip: a.chip,
                  focusId: a.focusId,
                  openCategorizeId: a.openCategorizeId,
                  waitingActions: WaitingActions(onCategorize: (i) => sheets.add(i.id)),
                )
              : const Scaffold(body: SizedBox()),
        );
      },
    ));
    await t.pump();
    unawaited(router.start());
    await t.pump();
    await t.pump(const Duration(seconds: 3)); // past lookupTimeout (2 s): the list is not ready yet
    await t.pumpAndSettle();
    repo.ready(); // the first ingest finishes
    await t.pump();
    await t.pump();
    await t.pumpAndSettle();
  }

  testWidgets('list slower than the lookup: the router keeps the row and the sheet request', (t) async {
    await run(t, _ColdSource(heldIdFor(4)), _LateRepo([_parsed(4)]));
    expect(opened.single.chip.name, 'todo');
    expect(opened.single.focusId, heldIdFor(4));
    expect(opened.single.openCategorizeId, heldIdFor(4));
  });

  testWidgets('a plain tap with a slow list: To do, no row, no sheet (as before)', (t) async {
    await run(t, _ColdSource(heldIdFor(4), launchCategorize: false), _LateRepo([_parsed(4)]));
    expect(opened.single.focusId, isNull);
    expect(opened.single.openCategorizeId, isNull);
  });

  group('the page behind it', () {
    final skip = !kAutoReadCompiled;

    testWidgets('cold start, list arrives late: the Categorize sheet opens for that item, once', (t) async {
      await run(t, _ColdSource(heldIdFor(4)), _LateRepo([_parsed(3), _parsed(4)]), page: true);
      expect(sheets, [heldIdFor(4)]);
    }, skip: skip);

    testWidgets('cold start, a ready (unparsed) item: the Categorize action runs for it (it parses first)', (t) async {
      await run(t, _ColdSource(heldIdFor(6)), _LateRepo([_ready(6)]), page: true);
      expect(sheets, [heldIdFor(6)]);
    }, skip: skip);

    testWidgets('cold start, the item is gone: To do only, no sheet', (t) async {
      await run(t, _ColdSource(heldIdFor(9)), _LateRepo([_parsed(3)]), page: true);
      expect(opened.single.chip.name, 'todo');
      expect(sheets, isEmpty);
    }, skip: skip);

    testWidgets('cold start, the item is unreadable: To do only, no sheet', (t) async {
      await run(t, _ColdSource(heldIdFor(7)), _LateRepo([_unreadable(7)]), page: true);
      expect(sheets, isEmpty);
    }, skip: skip);
  });
}
