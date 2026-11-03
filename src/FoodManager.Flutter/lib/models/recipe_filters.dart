import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'recipe.dart';

/// The Browse filters (#76). Two groups: [mainIngredients] matches when the recipe carries ANY
/// selected tag; [diets] matches only when the recipe carries EVERY selected tag. The groups
/// combine with AND. Values are lowercase recipe tags.
@immutable
class RecipeFilters {
  const RecipeFilters({this.mainIngredients = const <String>{}, this.diets = const <String>{}});

  /// The choices offered in the filter bar, in display order.
  static const List<String> mainIngredientOptions = <String>['chicken', 'beef', 'pork', 'fish', 'pasta', 'beans'];
  static const List<String> dietOptions = <String>['gluten-free', 'vegetarian', 'vegan', 'dairy-free'];

  final Set<String> mainIngredients;
  final Set<String> diets;

  bool get isEmpty => mainIngredients.isEmpty && diets.isEmpty;
  int get count => mainIngredients.length + diets.length;

  bool matches(Recipe recipe) {
    final Set<String> t = recipe.tags.toSet();
    if (mainIngredients.isNotEmpty && !mainIngredients.any(t.contains)) return false;
    return diets.every(t.contains);
  }

  RecipeFilters toggledMain(String value) =>
      RecipeFilters(mainIngredients: _toggle(mainIngredients, value), diets: diets);
  RecipeFilters toggledDiet(String value) =>
      RecipeFilters(mainIngredients: mainIngredients, diets: _toggle(diets, value));

  static Set<String> _toggle(Set<String> set, String value) =>
      set.contains(value) ? (Set<String>.of(set)..remove(value)) : (Set<String>.of(set)..add(value));

  /// "Chicken, Vegan": every active filter by name, for the summary line and the empty state.
  String describe() => <String>[...mainIngredients, ...diets].map(labelFor).join(', ');

  static String labelFor(String tag) => tag.isEmpty ? tag : '${tag[0].toUpperCase()}${tag.substring(1)}';

  Map<String, Object?> toJson() => <String, Object?>{
        'mainIngredients': mainIngredients.toList()..sort(),
        'diets': diets.toList()..sort(),
      };

  factory RecipeFilters.fromJson(Map<String, Object?> json) {
    Set<String> read(Object? v) => v is List ? v.whereType<String>().toSet() : <String>{};
    return RecipeFilters(mainIngredients: read(json['mainIngredients']), diets: read(json['diets']));
  }

  String encode() => jsonEncode(toJson());

  /// Never throws: stored filters that cannot be read mean "no filters".
  static RecipeFilters decode(String? stored) {
    if (stored == null) return const RecipeFilters();
    try {
      final Object? decoded = jsonDecode(stored);
      return decoded is Map ? RecipeFilters.fromJson(decoded.cast<String, Object?>()) : const RecipeFilters();
    } on FormatException {
      return const RecipeFilters();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is RecipeFilters && setEquals(other.mainIngredients, mainIngredients) && setEquals(other.diets, diets);

  @override
  int get hashCode => Object.hash(Object.hashAllUnordered(mainIngredients), Object.hashAllUnordered(diets));
}
