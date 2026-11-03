import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/pages/recipes_page.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// What a user sees when their 14 day free trial ends without a paid subscription: they are back
// to free, the premium screens give way to the paywall, and nothing they made is lost.

void main() {
  final DateTime start = DateTime.utc(2026, 11, 1);
  const Duration trial = Duration(days: 14);
  late DateTime clock;
  late EntitlementService entitlement;
  late InMemoryMyRecipesRepository myRecipes;

  const Recipe stew = Recipe(
    id: 'own-1',
    title: 'Gran stew',
    servings: 4,
    ingredients: <RecipeIngredient>[RecipeIngredient(quantity: 2, unit: 'kg', name: 'beef')],
  );

  Future<void> startTrial() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'premium_until': start.add(trial).toIso8601String(),
    });
    entitlement = EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService(), now: () => clock);
    await entitlement.hydrate();
    myRecipes = InMemoryMyRecipesRepository();
    await myRecipes.saveOwn(stew);
  }

  Future<void> pumpRecipes(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: RecipesPage(
        entitlement: entitlement,
        settings: SettingsService(),
        myRecipes: myRecipes,
        directions: FakeDirectionsFetcher(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() => clock = start.add(const Duration(days: 1)));

  testWidgets('on day 2 of the trial the user has their recipes and no paywall', (tester) async {
    await startTrial();
    await pumpRecipes(tester);

    expect(find.text('Gran stew'), findsOneWidget);
    expect(find.byType(PaywallPage), findsNothing);
  });

  testWidgets('when the 14 days end the open Recipes screen gives way to the paywall, without a restart',
      (tester) async {
    await startTrial();
    await pumpRecipes(tester);

    clock = start.add(trial).add(const Duration(minutes: 1));
    entitlement.refresh();
    await tester.pump();

    expect(find.byType(PaywallPage), findsOneWidget);
    expect(find.text('Gran stew'), findsNothing);
  });

  testWidgets('the recipes are kept while the user is free, and are back the moment they subscribe', (tester) async {
    await startTrial();
    await pumpRecipes(tester);
    clock = start.add(trial).add(const Duration(days: 2));
    entitlement.refresh();
    await tester.pump();
    expect(find.byType(PaywallPage), findsOneWidget);

    expect(myRecipes.own.value.map((Recipe r) => r.id), <String>['own-1'], reason: 'nothing was deleted');

    await tester.runAsync(entitlement.purchase);
    await tester.pumpAndSettle();

    expect(find.byType(PaywallPage), findsNothing);
    expect(find.text('Gran stew'), findsOneWidget);
  });
}
