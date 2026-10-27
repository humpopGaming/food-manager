import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart' show FmAddItemBar;
import 'package:food_manager/models/recipe_category.dart';
import 'package:food_manager/pages/recipe_categories_page.dart';
import 'package:food_manager/services/recipe_category_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The recipe categories page (P4h), laid out like the Shopping List's categories page: add one by name,
// tap one to change its icon or remove it.

void main() {
  late RecipeCategoryService service;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    service = RecipeCategoryService();
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: RecipeCategoriesPage(categories: service)));
    await tester.pumpAndSettle();
  }

  Future<void> doubleTap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  List<String> names() => service.categories.value.map((RecipeCategory c) => c.name).toList();

  testWidgets('lists the categories with their icons', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('recipe-category-main')), findsOneWidget);
    expect(find.byKey(const Key('recipe-category-desserts')), findsOneWidget);
    expect(find.text('🍰'), findsOneWidget);
  });

  testWidgets('the add field and button are the Shopping List\'s, without the quantity stepper', (tester) async {
    await pump(tester);
    expect(find.byType(FmAddItemBar), findsOneWidget);
    expect(find.byKey(const Key('fm-add-item-bar-name')), findsOneWidget);
    expect(find.byKey(const Key('fm-add-item-bar-submit')), findsOneWidget);
    expect(find.byKey(const Key('fm-add-item-bar-qty')), findsNothing);
    expect(find.byKey(const Key('fm-add-item-bar-qty-inc')), findsNothing);
    expect(find.byKey(const Key('fm-add-item-bar-qty-dec')), findsNothing);
  });

  testWidgets('rows have no arrows, and a single tap does nothing', (tester) async {
    await pump(tester);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    await tester.tap(find.byKey(const Key('recipe-category-sides')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fm-customize-category-sheet')), findsNothing);
    expect(find.textContaining('Double-tap'), findsOneWidget);
  });

  testWidgets('adding a name makes a category of the user\'s own', (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'slow cooker');
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
    await tester.pumpAndSettle();

    expect(names().last, 'Slow Cooker');
    expect(service.categories.value.last.icon, '🍴', reason: 'not a shopping icon');
    expect(find.byKey(const Key('recipe-category-slow cooker')), findsOneWidget);
  });

  testWidgets('a name that already exists says so and adds nothing', (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'main');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('You already have a category with that name'), findsOneWidget);
    expect(names().length, 7);
  });

  testWidgets('tapping a category opens the same sheet as the Shopping List, with no colour and a fixed name',
      (tester) async {
    await pump(tester);
    await doubleTap(tester, find.byKey(const Key('recipe-category-sides')));

    expect(find.byKey(const Key('fm-customize-category-sheet')), findsOneWidget);
    expect(find.byKey(const Key('fm-customize-category-swatch-grid')), findsNothing);
    expect(find.text('BACKGROUND COLOR'), findsNothing);
    expect(tester.widget<TextField>(find.byKey(const Key('fm-customize-category-name-field'))).readOnly, isTrue);
    expect(find.byIcon(Icons.edit), findsNothing, reason: 'a locked name shows no pencil');
  });

  testWidgets('removing a category from its sheet, after confirming, takes it off the list', (tester) async {
    await pump(tester);
    await doubleTap(tester, find.byKey(const Key('recipe-category-sauces')));
    await tester.tap(find.text('Delete Category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, Delete Category'));
    await tester.pumpAndSettle();

    expect(names(), isNot(contains('Sauces')));
    expect(find.byKey(const Key('recipe-category-sauces')), findsNothing);
  });

  testWidgets('with every category removed it says how to start again', (tester) async {
    for (final RecipeCategory c in List<RecipeCategory>.of(service.categories.value)) {
      await service.remove(c.name);
    }
    await pump(tester);
    expect(find.byKey(const Key('recipe-categories-empty')), findsOneWidget);
  });
}
