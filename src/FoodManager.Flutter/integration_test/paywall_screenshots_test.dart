import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/meal_plan.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/pages/category_management_page.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/planner_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/services/signed_in_account_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// NOT a regression test. It captures the screenshots shown on the paywall carousel
/// (`lib/pages/paywall_slides.dart`, `assets/paywall/`) from the real app on the emulator, with
/// invented demo data and every premium feature switched on. It never touches a server: recipes
/// and the planner are in-memory, and nothing here is added to `deploy/test-all.ps1` or CI.
///
/// Regenerate: see "Paywall screenshots" in integration_test/README.md.
///
/// PNGs are written to `<cache>/paywall_shots/` on the device; the README's adb commands pull them.
void main() {
  final IntegrationTestWidgetsFlutterBinding binding =
      IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capture the paywall carousel screenshots',
      (WidgetTester tester) async {
    final Directory cache = await getTemporaryDirectory();
    final Directory out = Directory('${cache.path}/paywall_shots');
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    // Fresh storage for the demo data, so nothing of a real install is read or changed.
    final Directory fresh = await cache.createTemp('fm_paywall_');
    PathProviderPlatform.instance = _FreshDirPathProvider(fresh);

    final DateTime now = DateTime.now();
    SharedPreferences.setMockInitialValues(<String, Object>{
      'premium_until':
          now.add(const Duration(days: 300)).toUtc().toIso8601String(),
      'analytics_disclosure_seen': true,
    });
    final EntitlementService entitlement = EntitlementService(
        provider: StubPurchaseProvider(), settings: SettingsService());
    await entitlement.hydrate();

    final InMemoryMyRecipesRepository recipes = InMemoryMyRecipesRepository();
    for (final Recipe r in _demoRecipes) {
      await recipes.saveOwn(r);
    }
    await recipes.setFavourite(_demoRecipes[0], true);
    await recipes.setFavourite(_demoRecipes[2], true);

    final InMemoryPlannerRepository planner = InMemoryPlannerRepository();
    await planner.save(_demoPlan(now), 0);

    // A signed-in demo account held in memory, so the planner can suggest meals. No server is called.
    final SessionTokenStore tokens =
        SessionTokenStore(store: _MemorySecureStore());
    await tokens.writeSessionToken('demo-token');
    final AuthService auth = AuthService(
      api: AuthApi(),
      sessionTokenStore: tokens,
      accountStore:
          _MemoryAccountStore(const SignedInAccount(email: 'demo@example.com')),
      deviceId: () async => 'demo-device',
    );
    await auth.hydrate();

    final AppServices services = AppServices(
      entitlementService: entitlement,
      myRecipesRepository: recipes,
      plannerRepository: planner,
      sessionTokenStore: tokens,
      authService: auth,
    );

    // Lists, a few category looks and the add history the suggestions are made from.
    final ShoppingList list =
        await services.listRepository.create('Weekly shop');
    await _seedList(services, list);
    final List<ShoppingList> lists =
        await services.listRepository.getAllOrdered();
    final ShoppingList weekly =
        lists.firstWhere((ShoppingList l) => l.name == 'Weekly shop');

    // The phone-shaped frame on the carousel is 9:20; the emulator is close enough that top-aligned
    // cover cropping hides the difference.
    await binding.convertFlutterSurfaceToImage();
    await tester.pumpWidget(_app(RootShellPage(services: services)));
    await _settle(tester);

    Future<void> shot(String name) async {
      await _settle(tester);
      await binding.pump();
      final List<int> bytes = await binding.takeScreenshot(name);
      File('${out.path}/$name.png').writeAsBytesSync(await _shrink(bytes));
    }

    Future<void> tab(String label) async {
      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text(label)));
      await _settle(tester);
    }

    // ---- Recipes ----------------------------------------------------------------------------
    await tab('Recipes');
    await shot('recipes_1');
    await tester.tap(find.text(_demoRecipes[1].title).first);
    await _settle(tester);
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.tap(find.byIcon(Icons.add).first);
    await _settle(tester);
    await shot('recipes_2');
    await tester.pageBack();
    await _settle(tester);

    // ---- Meal planner -----------------------------------------------------------------------
    await tab('Meal Planner');
    await shot('meal_planner_2');
    await tester.tap(find.byKey(const Key('planner-tab-planner')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('planner-suggest')));
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    await shot('meal_planner_1');

    // ---- Lists: ad free, suggestions ----------------------------------------------------------
    await tab('My Lists');
    await tester.tap(find.text('Weekly shop'));
    await _settle(tester);
    await shot('ad_free_1');
    // Typing goes to the test's own text input, so no real keyboard covers the screenshot.
    tester.testTextInput.register();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-name')));
    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'mi');
    await tester.pump(const Duration(milliseconds: 600));
    await shot('list_prediction_1');
    FocusManager.instance.primaryFocus?.unfocus();
    await _settle(tester);

    // ---- More icons and colours -------------------------------------------------------------
    await tester.pumpWidget(
        _app(CategoryManagementPage(services: services, list: weekly)));
    await _settle(tester);
    await shot('more_icons_1');
    final Finder row = find.text('Dairy').first;
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(row);
    await _settle(tester);
    await shot('more_icons_2');
  });
}

/// The real app inside a MaterialApp with the system bars' and keyboard's room taken out, so the
/// captures show the app alone: no empty strip where the status bar is, and no gap where the
/// keyboard would sit (the screenshot is of the Flutter surface only).
Widget _app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: FmAppTheme.light(),
      builder: (BuildContext context, Widget? child) =>
          MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: MediaQuery.removePadding(
            context: context, removeTop: true, child: child!),
      ),
      home: home,
    );

/// Scales a screenshot down to the width the paywall needs, so each file stays small.
Future<List<int>> _shrink(List<int> png) async {
  final ui.Codec codec =
      await ui.instantiateImageCodec(Uint8List.fromList(png), targetWidth: 600);
  final ui.Image image = (await codec.getNextFrame()).image;
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Lets loads, animations and timers finish in real time; `pumpAndSettle` alone returns early while
/// the repositories are still reading.
Future<void> _settle(WidgetTester tester) async {
  for (int i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  await tester.pumpAndSettle(const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
}

Future<void> _seedList(AppServices services, ShoppingList list) async {
  final List<Category> categories = await services.categoryRepository.getAll();
  Category named(String n) =>
      categories.firstWhere((Category c) => c.name == n);
  // A few category looks, using Premium icons and colours, so the list looks like a real person's.
  await services.categoryRepository
      .update(named('Produce').id, icon: '🍇', color: 'lemon-zest');
  await services.categoryRepository
      .update(named('Dairy').id, icon: '🧈', color: 'peach-cream');
  await services.categoryRepository
      .update(named('Bakery').id, icon: '🥖', color: 'lavender-mist');
  await services.categoryRepository
      .update(named('Meat & Fish').id, icon: '🥓', color: 'coral-blossom');
  await services.categoryRepository
      .update(named('Drinks').id, icon: '🫖', color: 'ocean-foam');

  final DateTime now = DateTime.now().toUtc();
  final repo = services.shoppingListRepositoryFor(list);
  Future<void> add(String name, String category,
      {double? quantity, String? unit, bool purchased = false}) async {
    await repo.add(ShoppingItem(
      id: '',
      name: name,
      categoryId: named(category).id,
      quantity: quantity,
      unit: unit,
      isPurchased: purchased,
      checkedAt: purchased ? now : null,
      createdAt: now,
      updatedAt: now,
    ));
  }

  await add('Bananas', 'Produce', quantity: 6);
  await add('Baby spinach', 'Produce', quantity: 1, unit: 'bag');
  await add('Tomatoes', 'Produce', quantity: 2, unit: 'punnets');
  await add('Whole milk', 'Dairy', quantity: 2, unit: 'L');
  await add('Greek yoghurt', 'Dairy');
  await add('Sourdough loaf', 'Bakery');
  await add('Chicken thighs', 'Meat & Fish', quantity: 1, unit: 'kg');
  await add('Tea bags', 'Drinks');
  await add('Eggs', 'Dairy', quantity: 12, purchased: true);
  await add('Butter', 'Dairy', purchased: true);

  // The add history the suggestions come from: habits, some typed more often than others.
  const Map<String, int> habits = <String, int>{
    'Milk': 9,
    'Mince': 4,
    'Mixed herbs': 3,
    'Mozzarella': 3,
    'Mushrooms': 5,
    'Mayonnaise': 2,
    'Bread': 8,
    'Bananas': 7,
  };
  for (final MapEntry<String, int> e in habits.entries) {
    for (int i = 0; i < e.value; i++) {
      await services.purchaseHistoryService.record(e.key);
    }
  }
}

final List<Recipe> _demoRecipes = <Recipe>[
  const Recipe(
    id: 'demo-1',
    title: 'Sunday roast chicken',
    prepMinutes: 20,
    cookMinutes: 90,
    servings: 4,
    tags: <String>['Main'],
    ingredients: <RecipeIngredient>[
      RecipeIngredient(quantity: 1, unit: 'whole', name: 'chicken'),
      RecipeIngredient(quantity: 800, unit: 'g', name: 'potatoes'),
      RecipeIngredient(quantity: 3, name: 'carrots'),
      RecipeIngredient(quantity: 2, unit: 'tbsp', name: 'olive oil'),
    ],
    method:
        'Roast the chicken at 200°C for about 90 minutes, with the vegetables underneath.',
  ),
  const Recipe(
    id: 'demo-2',
    title: 'Creamy mushroom pasta',
    prepMinutes: 10,
    cookMinutes: 20,
    servings: 2,
    tags: <String>['Main', 'vegetarian'],
    ingredients: <RecipeIngredient>[
      RecipeIngredient(quantity: 200, unit: 'g', name: 'penne'),
      RecipeIngredient(quantity: 250, unit: 'g', name: 'mushrooms'),
      RecipeIngredient(quantity: 150, unit: 'ml', name: 'double cream'),
      RecipeIngredient(quantity: 2, name: 'garlic cloves'),
      RecipeIngredient(quantity: 30, unit: 'g', name: 'parmesan'),
    ],
    method:
        'Cook the pasta. Fry the mushrooms and garlic, add the cream, then toss everything together.',
  ),
  const Recipe(
    id: 'demo-3',
    title: 'Lemon drizzle cake',
    prepMinutes: 15,
    cookMinutes: 45,
    servings: 8,
    tags: <String>['Desserts', 'vegetarian'],
    ingredients: <RecipeIngredient>[
      RecipeIngredient(quantity: 225, unit: 'g', name: 'self-raising flour'),
      RecipeIngredient(quantity: 225, unit: 'g', name: 'caster sugar'),
      RecipeIngredient(quantity: 4, name: 'eggs'),
      RecipeIngredient(quantity: 2, name: 'lemons'),
    ],
  ),
  const Recipe(
    id: 'demo-4',
    title: 'Chickpea and spinach curry',
    prepMinutes: 10,
    cookMinutes: 25,
    servings: 4,
    tags: <String>['Main', 'vegan'],
    ingredients: <RecipeIngredient>[
      RecipeIngredient(quantity: 2, unit: 'tins', name: 'chickpeas'),
      RecipeIngredient(quantity: 200, unit: 'g', name: 'baby spinach'),
      RecipeIngredient(quantity: 1, unit: 'tin', name: 'coconut milk'),
      RecipeIngredient(quantity: 2, unit: 'tbsp', name: 'curry paste'),
    ],
  ),
  const Recipe(
    id: 'demo-5',
    title: 'Tomato and basil soup',
    prepMinutes: 10,
    cookMinutes: 30,
    servings: 4,
    tags: <String>['Starters', 'vegan'],
    ingredients: <RecipeIngredient>[
      RecipeIngredient(quantity: 800, unit: 'g', name: 'tinned tomatoes'),
      RecipeIngredient(quantity: 1, name: 'onion'),
      RecipeIngredient(quantity: 1, unit: 'handful', name: 'basil'),
    ],
  ),
  const Recipe(
    id: 'demo-6',
    title: 'Salmon with greens',
    prepMinutes: 10,
    cookMinutes: 15,
    servings: 2,
    tags: <String>['Main'],
    ingredients: <RecipeIngredient>[
      RecipeIngredient(quantity: 2, name: 'salmon fillets'),
      RecipeIngredient(quantity: 200, unit: 'g', name: 'tenderstem broccoli'),
      RecipeIngredient(quantity: 1, name: 'lemon'),
    ],
  ),
];

PlannerDocument _demoPlan(DateTime now) {
  final DateTime monday = DateTime(now.year, now.month, now.day)
      .subtract(Duration(days: now.weekday - 1));
  final List<Recipe> mains = <Recipe>[
    _demoRecipes[1],
    _demoRecipes[3],
    _demoRecipes[5],
    _demoRecipes[4],
    _demoRecipes[0]
  ];
  final List<Recipe> lunches = <Recipe>[_demoRecipes[4], _demoRecipes[3]];
  return PlannerDocument(
    config: const PlannerConfig(people: 2, days: 7),
    entries: <PlanEntry>[
      for (int d = 0; d < 5; d++)
        PlanEntry(
          id: 'lunch-$d',
          date: dateKey(monday.add(Duration(days: d))),
          meal: MealType.lunch,
          recipeId: lunches[d % lunches.length].id,
          title: lunches[d % lunches.length].title,
          servings: 2,
        ),
      for (int d = 0; d < 7; d++)
        PlanEntry(
          id: 'plan-$d',
          date: dateKey(monday.add(Duration(days: d))),
          meal: MealType.dinner,
          recipeId: mains[d % mains.length].id,
          title: mains[d % mains.length].title,
          servings: 2,
        ),
    ],
  );
}

class _FreshDirPathProvider extends PathProviderPlatform {
  _FreshDirPathProvider(this._dir);
  final Directory _dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => _dir.path;

  @override
  Future<String?> getTemporaryPath() async => _dir.path;
}

class _MemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);
}

class _MemoryAccountStore extends SignedInAccountStore {
  _MemoryAccountStore(this._stored);

  SignedInAccount? _stored;

  @override
  Future<SignedInAccount?> read() async => _stored;

  @override
  Future<void> write(SignedInAccount account) async => _stored = account;

  @override
  Future<void> clear() async => _stored = null;
}
