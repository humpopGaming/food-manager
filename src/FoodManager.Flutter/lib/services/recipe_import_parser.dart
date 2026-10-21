import '../models/ingredient_parser.dart';
import '../models/recipe.dart';
import '../models/recipe_draft.dart' show maxRecipeServings;
import 'recipe_jsonld.dart';

const int _maxIngredients = 100;
const int _maxTitleLength = 120;
const int _maxMinutes = 24 * 60;

/// What the user's phone could read off a recipe page, to fill the New recipe form for them to
/// check: facts and a link only. The method and the description are deliberately never read, and
/// nothing here is stored until the user saves the recipe.
class ImportedRecipe {
  const ImportedRecipe({
    required this.title,
    required this.ingredients,
    required this.sourceUrl,
    required this.sourceName,
    this.servings,
    this.prepMinutes,
    this.cookMinutes,
    this.tags = const <String>[],
  });

  final String title;
  final List<RecipeIngredient> ingredients;
  final String sourceUrl;
  final String sourceName;

  /// Null when the page did not say, or said something the form cannot hold; the user is asked.
  final int? servings;
  final int? prepMinutes;
  final int? cookMinutes;

  /// Only the tags the Meal Planner understands (breakfast, lunch, dinner and the four diets) that the
  /// page itself declares; a diet is never guessed from the ingredients.
  final List<String> tags;
}

final RegExp _siteName = RegExp(
  r'''<meta\b[^>]*\bproperty\s*=\s*["']og:site_name["'][^>]*\bcontent\s*=\s*["']([^"']*)["']''',
  caseSensitive: false,
);

/// Reads a recipe page's schema.org `Recipe` data. Null when the page has none the form could use
/// (no recipe, no title, or no ingredients), so the caller can say "that is not a recipe page".
ImportedRecipe? extractRecipeForImport(String html, Uri pageUrl) {
  for (final Map<Object?, Object?> node in recipeNodes(html)) {
    final String title = _clip(plainText(_text(node['name'])), _maxTitleLength);
    if (title.isEmpty) continue;

    final List<RecipeIngredient> ingredients = <RecipeIngredient>[];
    final Object? lines = node['recipeIngredient'] ?? node['ingredients'];
    if (lines is List) {
      for (final Object? line in lines) {
        if (ingredients.length >= _maxIngredients) break;
        if (line is! String) continue;
        final RecipeIngredient? parsed = parseIngredientLine(plainText(line));
        if (parsed != null) ingredients.add(parsed);
      }
    }
    if (ingredients.isEmpty) continue;

    final int? total = _minutes(node['totalTime']);
    final int? prep = _minutes(node['prepTime']);
    final int? cook = _minutes(node['cookTime']);
    return ImportedRecipe(
      title: title,
      ingredients: ingredients,
      sourceUrl: pageUrl.removeFragment().toString(),
      sourceName: _siteNameFor(node, html, pageUrl),
      servings: _servings(node['recipeYield']),
      prepMinutes: prep,
      cookMinutes: cook ?? (prep == null ? total : null),
      tags: _plannerTags(node),
    );
  }
  return null;
}

const Map<String, String> _knownTags = <String, String>{
  'breakfast': 'Breakfast',
  'lunch': 'Lunch',
  'dinner': 'Dinner',
  'vegetarian': 'Vegetarian',
  'vegan': 'Vegan',
  'gluten-free': 'Gluten-free',
  'gluten free': 'Gluten-free',
  'dairy-free': 'Dairy-free',
  'dairy free': 'Dairy-free',
};

const Map<String, String> _dietTypes = <String, String>{
  'vegetariandiet': 'Vegetarian',
  'vegandiet': 'Vegan',
  'glutenfreediet': 'Gluten-free',
};

/// The meal and diet tags a page declares, in the form the recipe form's one-tap chips use.
List<String> _plannerTags(Map<Object?, Object?> node) {
  final List<String> tags = <String>[];
  void add(String? tag) {
    if (tag != null && !tags.contains(tag)) tags.add(tag);
  }

  Iterable<String> strings(Object? v) sync* {
    if (v is String) yield v;
    if (v is List) {
      for (final Object? e in v) {
        yield* strings(e);
      }
    }
  }

  for (final String raw in strings(node['suitableForDiet'])) {
    add(_dietTypes[raw.split('/').last.toLowerCase()]);
  }
  for (final String raw in <String>[...strings(node['recipeCategory']), ...strings(node['keywords'])]) {
    for (final String piece in raw.split(RegExp(r'[,;]'))) {
      add(_knownTags[plainText(piece).toLowerCase()]);
    }
  }
  if (tags.contains('Vegan')) {
    add('Vegetarian');
    add('Dairy-free');
  }
  return tags;
}

String _text(Object? value) => value is String ? value : '';

String _clip(String text, int max) => text.length > max ? text.substring(0, max).trimRight() : text;

String _siteNameFor(Map<Object?, Object?> node, String html, Uri pageUrl) {
  final Object? publisher = node['publisher'];
  final String fromPublisher = plainText(
    publisher is Map ? _text(publisher['name']) : _text(publisher),
  );
  if (fromPublisher.isNotEmpty) return _clip(fromPublisher, 80);
  final String? fromMeta = _siteName.firstMatch(html)?.group(1);
  if (fromMeta != null && plainText(fromMeta).isNotEmpty) return _clip(plainText(fromMeta), 80);
  final String host = pageUrl.host;
  return host.startsWith('www.') ? host.substring(4) : host;
}

/// "Serves 6-8", ["4", "4 servings"], 3 -> the first whole number the form allows.
int? _servings(Object? value) {
  final List<Object?> options = value is List ? value : <Object?>[value];
  for (final Object? option in options) {
    final int? n = option is num ? option.toInt() : int.tryParse(RegExp(r'\d+').firstMatch('$option')?.group(0) ?? '');
    if (n != null && n >= 1 && n <= maxRecipeServings) return n;
  }
  return null;
}

/// ISO 8601 duration ("PT1H30M", "P0DT45M") -> whole minutes, or null when absent, zero or odd.
int? _minutes(Object? value) {
  if (value is! String) return null;
  final RegExpMatch? m =
      RegExp(r'^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$').firstMatch(value.trim().toUpperCase());
  if (m == null) return null;
  int part(int i) => int.tryParse(m.group(i) ?? '') ?? 0;
  final int minutes = part(1) * 1440 + part(2) * 60 + part(3) + (part(4) / 60).round();
  return minutes > 0 && minutes <= _maxMinutes ? minutes : null;
}
