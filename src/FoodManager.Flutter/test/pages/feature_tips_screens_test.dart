import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/feature_tips_service.dart';
import 'package:food_manager/services/guided_tour_service.dart';

import '../test_support.dart';

String _tipText(AppFeature feature) => featureTips.firstWhere((FeatureTip t) => t.feature == feature).text;

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('My Lists shows a tip for an unused feature; closing it brings the next one', (tester) async {
    final AppServices services = AppServices();
    await tester.runAsync(services.featureTips.hydrate);
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    expect(find.text(_tipText(AppFeature.editList)), findsOneWidget);
    await tester.tap(find.byKey(const Key('tip-close')));
    await settleRealIO(tester);

    expect(find.text(_tipText(AppFeature.editList)), findsNothing);
    expect(find.text(_tipText(AppFeature.createList)), findsOneWidget);
  });

  testWidgets('no tips while they are turned off, or while the tour is running', (tester) async {
    final AppServices services = AppServices();
    await tester.runAsync(services.featureTips.hydrate);
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));
    expect(find.byKey(const Key('tip-close')), findsOneWidget);

    services.guidedTour.start(TourSource.settings);
    await settleRealIO(tester);
    expect(find.byKey(const Key('tip-close')), findsNothing);
    services.guidedTour.skip();
    await settleRealIO(tester);
    expect(find.byKey(const Key('tip-close')), findsOneWidget);

    await tester.runAsync(() => services.featureTips.setEnabled(false));
    await settleRealIO(tester);
    expect(find.byKey(const Key('tip-close')), findsNothing);
  });

  testWidgets('an empty list skips the item tips and suggests categories instead',
      (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      await services.featureTips.hydrate();
      list = (await services.listRepository.getAllOrdered()).first;
    });
    addTearDown(services.categorisationOutcomeTracker.dispose);
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    expect(find.text(_tipText(AppFeature.manageCategories)), findsOneWidget);
    expect(find.text(_tipText(AppFeature.strikeThrough)), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
