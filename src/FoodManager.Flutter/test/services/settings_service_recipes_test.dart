import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe_filters.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('"I usually cook for" defaults to 2', () async {
    expect(await SettingsService().getCookForCount(), 2);
  });

  test('the cook-for count is saved and kept within 1 to 12', () async {
    final SettingsService s = SettingsService();
    await s.setCookForCount(5);
    expect(await SettingsService().getCookForCount(), 5);
    await s.setCookForCount(0);
    expect(await s.getCookForCount(), 1);
    await s.setCookForCount(99);
    expect(await s.getCookForCount(), SettingsService.maxCookForCount);
  });

  test('recipe filters default to none, persist, and clear', () async {
    final SettingsService s = SettingsService();
    expect((await s.getRecipeFilters()).isEmpty, isTrue);

    const RecipeFilters f = RecipeFilters(mainIngredients: <String>{'chicken'}, diets: <String>{'vegan'});
    await s.setRecipeFilters(f);
    expect(await SettingsService().getRecipeFilters(), f);

    await s.setRecipeFilters(const RecipeFilters());
    expect((await SettingsService().getRecipeFilters()).isEmpty, isTrue);
  });

  test('unreadable stored filters mean no filters', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{'recipe_filters': '{{{'});
    expect((await SettingsService().getRecipeFilters()).isEmpty, isTrue);
  });
}
