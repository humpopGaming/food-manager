import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

/// Records every route's `settings.name` as it's pushed, so a test can
/// assert on it — a bare `MaterialPageRoute` with no `RouteSettings.name`
/// reports `null`, which `FirebaseAnalyticsObserver` (main.dart) falls back
/// to `/` for. Bug #4 (2026-09-26 QA pass): every pushed route in the app
/// was doing exactly that, so Firebase Analytics could never tell one
/// screen's `screen_view` apart from another's.
class _RecordingNavigatorObserver extends NavigatorObserver {
  final List<String?> pushedNames = <String?>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushedNames.add(route.settings.name);
  }
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('Lists Home -> a list -> Manage Categories each push a distinct, non-null route name',
      (tester) async {
    final AppServices services = AppServices();
    final _RecordingNavigatorObserver observer = _RecordingNavigatorObserver();
    await pumpWithRealIO(
      tester,
      MaterialApp(
        navigatorObservers: <NavigatorObserver>[observer],
        home: ListsHomePage(services: services),
      ),
    );

    await tester.tap(find.text('My List'));
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Manage Categories'));
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    // pushedNames[0] is the app's own initial route ("/", from MaterialApp's
    // `home:`) — this test only cares about the two screens explicitly
    // pushed after that.
    expect(observer.pushedNames.skip(1), <String?>['/shopping-list', '/shopping-list/manage-categories']);
    expect(observer.pushedNames, everyElement(isNotNull));
    expect(observer.pushedNames.toSet(), hasLength(3), reason: 'each screen must get a distinct name');

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
