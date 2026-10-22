import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe_category.dart';
import 'package:food_manager/services/recipe_category_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The user's recipe categories (P4h): defaults, their own, a different icon, removal, and keeping them.

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  List<String> names(RecipeCategoryService s) => s.categories.value.map((RecipeCategory c) => c.name).toList();

  test('starts with the defaults and writes nothing until the user changes something', () async {
    final RecipeCategoryService service = RecipeCategoryService();
    await service.hydrate();
    expect(names(service), <String>['Main', 'Sides', 'Desserts', 'Starters', 'Snacks', 'Drinks', 'Sauces']);
    expect((await SharedPreferences.getInstance()).getString(RecipeCategoryService.prefsKey), isNull);
  });

  test('adds a category of their own, with the name tidied, and keeps it across a restart', () async {
    final RecipeCategoryService service = RecipeCategoryService();
    expect(await service.add('  Slow   cooker ', '🍲'), RecipeCategoryAdd.added);
    expect(names(service).last, 'Slow cooker');
    expect(service.categories.value.last.icon, '🍲');

    final RecipeCategoryService after = RecipeCategoryService();
    await after.hydrate();
    expect(names(after).last, 'Slow cooker');
    expect(names(after).length, 8);
  });

  test('refuses an empty name, a duplicate (any case), a comma, a long name and too many', () async {
    final RecipeCategoryService service = RecipeCategoryService();
    expect(await service.add('   ', '🍲'), RecipeCategoryAdd.empty);
    expect(await service.add('main', '🍲'), RecipeCategoryAdd.duplicate);
    expect(await service.add('Soups, stews', '🍲'), RecipeCategoryAdd.badCharacters);
    expect(await service.add('x' * 31, '🍲'), RecipeCategoryAdd.badCharacters);
    expect(names(service).length, 7);

    for (int i = 0; service.categories.value.length < RecipeCategoryService.maxCategories; i++) {
      expect(await service.add('Extra $i', '🍲'), RecipeCategoryAdd.added);
    }
    expect(await service.add('One more', '🍲'), RecipeCategoryAdd.full);
  });

  test('changes the icon of a category and ignores one that is not there', () async {
    final RecipeCategoryService service = RecipeCategoryService();
    await service.setIcon('desserts', '🍮');
    expect(service.categories.value.firstWhere((RecipeCategory c) => c.name == 'Desserts').icon, '🍮');
    await service.setIcon('Nope', '🍮');
    expect(names(service).length, 7);
  });

  test('removes a category, defaults included, and the removal is kept', () async {
    final RecipeCategoryService service = RecipeCategoryService();
    await service.remove('Sauces');
    await service.remove('nope');
    expect(names(service), isNot(contains('Sauces')));

    final RecipeCategoryService after = RecipeCategoryService();
    await after.hydrate();
    expect(names(after).length, 6);
  });

  test('an unreadable saved list is reported and the defaults stay', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{RecipeCategoryService.prefsKey: 'not json'});
    final List<String> reported = <String>[];
    final RecipeCategoryService service =
        RecipeCategoryService(onError: (Object e, StackTrace? s, String area) => reported.add(area));
    await service.hydrate();
    expect(names(service).length, 7);
    expect(reported, <String>['recipe_categories.hydrate']);
  });
}
