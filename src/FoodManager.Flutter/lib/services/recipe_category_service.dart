import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/recipe_category.dart';
import 'error_reporting_service.dart';

/// The result of asking to add a category.
enum RecipeCategoryAdd { added, empty, duplicate, full, badCharacters }

/// The user's recipe categories (the filter chips on My recipes and the category choices in the recipe
/// form). Kept on the device, in the app's preferences, so it works with no connection; the category
/// itself travels with each recipe as a tag. Starts as [defaultRecipeCategories] and is only written
/// once the user changes it. Nothing here ever throws: a storage failure is reported and the change is
/// kept for this session.
class RecipeCategoryService {
  RecipeCategoryService({ErrorReporter? onError}) : _onError = onError;

  static const String prefsKey = 'recipe_categories';
  static const int maxCategories = 30;
  static const int maxNameLength = 30;

  final ErrorReporter? _onError;
  final ValueNotifier<List<RecipeCategory>> _categories = ValueNotifier<List<RecipeCategory>>(defaultRecipeCategories);

  ValueListenable<List<RecipeCategory>> get categories => _categories;

  /// Loads the saved list, if there is one. Safe to call more than once.
  Future<void> hydrate() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? saved = prefs.getString(prefsKey);
      if (saved == null) return;
      final List<dynamic> decoded = jsonDecode(saved) as List<dynamic>;
      _categories.value = <RecipeCategory>[
        for (final dynamic entry in decoded) RecipeCategory.fromJson(entry as Map<String, dynamic>),
      ];
    } catch (error, stack) {
      _onError?.call(error, stack, 'recipe_categories.hydrate');
    }
  }

  /// Adds a category called [name] with [icon]. Names are kept to one tag's worth: no commas (the tags
  /// box is split on them), at most [maxNameLength] characters, and not the same as one already there.
  Future<RecipeCategoryAdd> add(String name, String icon) async {
    final String clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.isEmpty) return RecipeCategoryAdd.empty;
    if (clean.contains(',') || clean.length > maxNameLength) return RecipeCategoryAdd.badCharacters;
    if (_categories.value.any((RecipeCategory c) => c.name.toLowerCase() == clean.toLowerCase())) {
      return RecipeCategoryAdd.duplicate;
    }
    if (_categories.value.length >= maxCategories) return RecipeCategoryAdd.full;
    await _save(<RecipeCategory>[..._categories.value, RecipeCategory(name: clean, icon: icon)]);
    return RecipeCategoryAdd.added;
  }

  /// Changes the emoji of the category called [name]. A name that is not there is ignored.
  Future<void> setIcon(String name, String icon) async {
    final String lower = name.toLowerCase();
    if (!_categories.value.any((RecipeCategory c) => c.name.toLowerCase() == lower)) return;
    await _save(<RecipeCategory>[
      for (final RecipeCategory c in _categories.value)
        if (c.name.toLowerCase() == lower) RecipeCategory(name: c.name, icon: icon) else c,
    ]);
  }

  /// Removes the category called [name]. Recipes keep the tag (it is just a word on them); adding the
  /// same name again brings the category back with those recipes in it.
  Future<void> remove(String name) async {
    final String lower = name.toLowerCase();
    await _save(<RecipeCategory>[
      for (final RecipeCategory c in _categories.value)
        if (c.name.toLowerCase() != lower) c,
    ]);
  }

  Future<void> _save(List<RecipeCategory> next) async {
    _categories.value = next;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          prefsKey, jsonEncode(<Map<String, dynamic>>[for (final RecipeCategory c in next) c.toJson()]));
    } catch (error, stack) {
      _onError?.call(error, stack, 'recipe_categories.save');
    }
  }
}
