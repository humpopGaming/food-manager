import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/meal_planner_page.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/pages/recipes_page.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/fake_recipe_source.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<EntitlementService> _entitlement({required bool premium}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    if (premium) 'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
  });
  final EntitlementService e = EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService());
  await e.hydrate();
  return e;
}

void main() {
  final Map<String, Widget Function(EntitlementService)> tabs = <String, Widget Function(EntitlementService)>{
    'Meal Planner': (EntitlementService e) => MealPlannerPage(entitlement: e),
    'Recipes': (EntitlementService e) => RecipesPage(
          entitlement: e,
          source: FakeRecipeSource(),
          settings: SettingsService(),
          myRecipes: InMemoryMyRecipesRepository(),
          directions: FakeDirectionsFetcher(),
        ),
  };

  for (final MapEntry<String, Widget Function(EntitlementService)> tab in tabs.entries) {
    testWidgets('${tab.key}: a free user gets a Go Premium button that opens the paywall', (tester) async {
      final EntitlementService entitlement = await _entitlement(premium: false);
      await tester.pumpWidget(MaterialApp(home: tab.value(entitlement)));

      expect(find.text('Go Premium'), findsOneWidget);
      await tester.tap(find.text('Go Premium'));
      // The paywall rotates for ever, so it never settles: let the route finish opening instead.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PaywallPage), findsOneWidget);
    });

    testWidgets('${tab.key}: a premium user sees no upsell button', (tester) async {
      final EntitlementService entitlement = await _entitlement(premium: true);
      await tester.pumpWidget(MaterialApp(home: tab.value(entitlement)));

      expect(find.text('Go Premium'), findsNothing);
    });

    testWidgets('${tab.key}: the button disappears once the user subscribes', (tester) async {
      final EntitlementService entitlement = await _entitlement(premium: false);
      await tester.pumpWidget(MaterialApp(home: tab.value(entitlement)));
      expect(find.text('Go Premium'), findsOneWidget);

      await tester.runAsync(entitlement.purchase);
      await tester.pump();
      expect(find.text('Go Premium'), findsNothing);
    });
  }
}
