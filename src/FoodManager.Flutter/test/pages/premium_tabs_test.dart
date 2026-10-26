import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/meal_planner_page.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/pages/paywall_slides.dart';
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

  final Map<String, Feature> startsOn = <String, Feature>{
    'Meal Planner': Feature.mealPlanner,
    'Recipes': Feature.recipes,
  };

  for (final MapEntry<String, Widget Function(EntitlementService)> tab in tabs.entries) {
    testWidgets('${tab.key}: a free user is shown the paywall slideshow, starting on this feature', (tester) async {
      final EntitlementService entitlement = await _entitlement(premium: false);
      await tester.pumpWidget(MaterialApp(home: tab.value(entitlement)));
      await tester.pump();

      expect(find.byType(PaywallPage), findsOneWidget);
      final PaywallSlide first = paywallSlides.firstWhere((PaywallSlide s) => s.feature == startsOn[tab.key]);
      expect(find.text(first.title), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Go Premium'), findsNothing, reason: 'the old placeholder button is gone');
      expect(find.byTooltip('Close'), findsNothing, reason: 'a tab has nowhere to close to');
    });

    testWidgets('${tab.key}: Continue opens the trial screen, and it can be backed out of', (tester) async {
      final EntitlementService entitlement = await _entitlement(premium: false);
      await tester.pumpWidget(MaterialApp(home: tab.value(entitlement)));
      await tester.pump();

      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('How your free trial works'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PaywallPage), findsOneWidget);
    });

    testWidgets('${tab.key}: a premium user sees no paywall', (tester) async {
      final EntitlementService entitlement = await _entitlement(premium: true);
      await tester.pumpWidget(MaterialApp(home: tab.value(entitlement)));
      await tester.pump();

      expect(find.byType(PaywallPage), findsNothing);
      expect(find.text('Go Premium'), findsNothing);
    });

    testWidgets('${tab.key}: the paywall gives way to the feature once the user subscribes', (tester) async {
      final EntitlementService entitlement = await _entitlement(premium: false);
      await tester.pumpWidget(MaterialApp(home: tab.value(entitlement)));
      await tester.pump();
      expect(find.byType(PaywallPage), findsOneWidget);

      await tester.runAsync(entitlement.purchase);
      await tester.pump();
      expect(find.byType(PaywallPage), findsNothing);
    });
  }
}
