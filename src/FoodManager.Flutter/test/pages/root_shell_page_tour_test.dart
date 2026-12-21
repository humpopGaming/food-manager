import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/guided_tour_layer.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/guided_tour_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('guided-tour-next')).hitTestable());
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));
  }

  bool spotlit(WidgetTester tester, AppServices services, TourTarget target) {
    final Finder spot = find.byKey(const Key('guided-tour-spotlight'));
    final Finder part = find.byKey(services.guidedTour.keyFor(target));
    if (spot.evaluate().isEmpty || part.evaluate().isEmpty) return false;
    return tester.getRect(spot).contains(tester.getCenter(part));
  }

  testWidgets('the tour walks the real screens, opening a list on its own, and puts a spotlight on each part',
      (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(
      tester,
      MaterialApp(
        builder: (BuildContext context, Widget? child) => GuidedTourLayer(tour: services.guidedTour, child: child!),
        home: RootShellPage(services: services),
      ),
    );

    services.guidedTour.start(TourSource.settings);
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Step 1 of ${tourSteps.length}'), findsOneWidget);
    expect(find.byType(ListsHomePage), findsOneWidget);
    expect(spotlit(tester, services, TourTarget.addList), isTrue);

    await next(tester);
    expect(spotlit(tester, services, TourTarget.firstList), isTrue);

    await next(tester); // Add items: the tour opens the first list itself.
    expect(find.byType(ShoppingListPage), findsOneWidget);
    expect(spotlit(tester, services, TourTarget.addItem), isTrue);

    await next(tester);
    expect(spotlit(tester, services, TourTarget.items), isTrue);

    await next(tester);
    expect(spotlit(tester, services, TourTarget.listOptions), isTrue);

    await next(tester);
    expect(spotlit(tester, services, TourTarget.settingsTab), isTrue);
    expect(find.text('Finish'), findsOneWidget);

    await next(tester);
    expect(services.guidedTour.isRunning, isFalse);
    expect(find.byKey(const Key('guided-tour-card')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('starting the tour from another tab goes back to My Lists', (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(
      tester,
      MaterialApp(
        builder: (BuildContext context, Widget? child) => GuidedTourLayer(tour: services.guidedTour, child: child!),
        home: RootShellPage(services: services),
      ),
    );
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Settings')));
    await settleRealIO(tester);

    services.guidedTour.start(TourSource.settings);
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    expect(spotlit(tester, services, TourTarget.addList), isTrue);
    services.guidedTour.skip();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
