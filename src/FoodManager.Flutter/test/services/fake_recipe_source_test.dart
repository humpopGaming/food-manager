import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/models/recipe_filters.dart';
import 'package:food_manager/services/fake_recipe_source.dart';
import 'package:food_manager/services/recipe_service.dart';

Future<List<Recipe>> _everything(RecipeSource source, {String query = '', RecipeFilters? filters}) async {
  final List<Recipe> all = <Recipe>[];
  for (int page = 0;; page++) {
    final RecipePage p = await source.search(query: query, filters: filters ?? const RecipeFilters(), page: page);
    all.addAll(p.recipes);
    if (!p.hasMore) return all;
  }
}

void main() {
  late FakeRecipeSource source;
  setUp(() => source = FakeRecipeSource());

  test('serves at least 20 varied fixtures with unique ids', () async {
    final List<Recipe> all = await _everything(source);
    expect(all.length, greaterThanOrEqualTo(20));
    expect(all.map((Recipe r) => r.id).toSet().length, all.length);
    final Set<String> tags = all.expand((Recipe r) => r.tags).toSet();
    expect(tags.containsAll(RecipeFilters.mainIngredientOptions), isTrue);
    expect(tags.containsAll(RecipeFilters.dietOptions), isTrue);
  });

  test('paging: pages are disjoint, full until the last, and hasMore is false at the end', () async {
    final RecipePage first = await source.search(page: 0, pageSize: 10);
    final RecipePage second = await source.search(page: 1, pageSize: 10);
    expect(first.recipes.length, 10);
    expect(first.hasMore, isTrue);
    expect(
        <String>{...first.recipes.map((Recipe r) => r.id)}.intersection(second.recipes.map((Recipe r) => r.id).toSet()),
        isEmpty);

    final List<Recipe> all = await _everything(source);
    final RecipePage last = await source.search(page: (all.length - 1) ~/ 10, pageSize: 10);
    expect(last.hasMore, isFalse);
    expect(await source.search(page: 99), isA<RecipePage>().having((RecipePage p) => p.recipes, 'recipes', isEmpty));
  });

  test('search matches the title, case-insensitively', () async {
    final List<Recipe> hits = await _everything(source, query: 'CURRY');
    expect(hits, isNotEmpty);
    expect(hits.every((Recipe r) => r.title.toLowerCase().contains('curry') || _ingredientText(r).contains('curry')),
        isTrue);
  });

  test('search matches ingredient names, and a prefix of a word', () async {
    final List<Recipe> byIngredient = await _everything(source, query: 'coconut milk');
    expect(byIngredient, isNotEmpty);
    expect(
        byIngredient.every((Recipe r) => _ingredientText(r).contains('coconut') && _ingredientText(r).contains('milk')),
        isTrue);

    final List<Recipe> prefix = await _everything(source, query: 'chick');
    expect(prefix, isNotEmpty);
  });

  test('every word of a multi-word query must match somewhere in the recipe', () async {
    final List<Recipe> both = await _everything(source, query: 'chicken rice');
    final List<Recipe> chickenOnly = await _everything(source, query: 'chicken');
    expect(both.length, lessThan(chickenOnly.length));
    for (final Recipe r in both) {
      final String text = '${r.title.toLowerCase()} ${_ingredientText(r)}';
      expect(text, contains('chicken'));
      expect(text, contains('rice'));
    }
  });

  test('a query that matches nothing returns an empty page', () async {
    final RecipePage p = await source.search(query: 'zzzzqqq');
    expect(p.recipes, isEmpty);
    expect(p.hasMore, isFalse);
  });

  test('filters are applied with main = any, diet = every, and combine with the query', () async {
    final List<Recipe> chickenOrFish =
        await _everything(source, filters: const RecipeFilters(mainIngredients: <String>{'chicken', 'fish'}));
    expect(chickenOrFish, isNotEmpty);
    expect(chickenOrFish.every((Recipe r) => r.tags.contains('chicken') || r.tags.contains('fish')), isTrue);

    final List<Recipe> vegan = await _everything(source, filters: const RecipeFilters(diets: <String>{'vegan'}));
    expect(vegan, isNotEmpty);
    expect(vegan.every((Recipe r) => r.tags.contains('vegan')), isTrue);

    final List<Recipe> none = await _everything(source,
        query: 'chicken', filters: const RecipeFilters(diets: <String>{'vegan'}, mainIngredients: <String>{'beef'}));
    expect(none, isEmpty);
  });

  test('get returns a recipe by id, and null for an unknown id', () async {
    final Recipe first = (await source.search()).recipes.first;
    expect((await source.get(first.id))?.title, first.title);
    expect(await source.get('nope'), isNull);
  });

  test('when unavailable, search and get fail with RecipeSourceUnavailable (no connection)', () async {
    source.unavailable = true;
    await expectLater(source.search(), throwsA(isA<RecipeSourceUnavailable>()));
    await expectLater(source.get('x'), throwsA(isA<RecipeSourceUnavailable>()));
  });

  test('no fixture carries method text from another site', () async {
    final List<Recipe> all = await _everything(source);
    expect(all.every((Recipe r) => r.method == null), isTrue);
  });
}

String _ingredientText(Recipe r) => r.ingredients.map((RecipeIngredient i) => i.name.toLowerCase()).join(' | ');
