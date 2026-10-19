import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/recipe.dart';
import 'error_reporting_service.dart';
import 'json_store.dart';

/// The user's own recipe collection (#76): for now their favourites, later the recipes they write
/// themselves (P4b) and, with the server API, the same data on their account (P4c). Pages bind to
/// [favourites] and call [setFavourite]; where it is stored is this interface's business.
///
/// A favourite keeps a copy of the recipe's facts (title, ingredients, times, link), so the
/// favourites list opens with no connection. Indexed recipes carry no method text, so none is kept.
abstract class MyRecipesRepository {
  /// Favourite recipes, most recently favourited first. Updates the moment [setFavourite] succeeds.
  ValueListenable<List<Recipe>> get favourites;

  bool isFavourite(String recipeId);

  /// Reads the stored favourites. Never throws; call once when the Recipes tab opens.
  Future<void> load();

  /// Adds or removes [recipe] from the favourites. Throws if it could not be saved, in which case
  /// the favourites are left exactly as they were.
  Future<void> setFavourite(Recipe recipe, bool favourite);
}

/// Stores favourites in one JSON file under the app documents directory.
class JsonMyRecipesRepository implements MyRecipesRepository {
  JsonMyRecipesRepository({ErrorReporter? onError})
      : _onError = onError,
        _store = JsonStore(fileName: 'my_recipes.json', seedAssetPath: 'assets/data/my_recipes.json');

  final ErrorReporter? _onError;
  final JsonStore _store;
  final ValueNotifier<List<Recipe>> _favourites = ValueNotifier<List<Recipe>>(const <Recipe>[]);

  @override
  ValueListenable<List<Recipe>> get favourites => _favourites;

  @override
  bool isFavourite(String recipeId) => _favourites.value.any((Recipe r) => r.id == recipeId);

  @override
  Future<void> load() async {
    try {
      _favourites.value = _decode(await _store.read());
    } catch (error, stack) {
      // A file that cannot be read means no favourites, not a broken screen. Report it, then make
      // the file usable again so the next save works.
      _onError?.call(error, stack, 'my_recipes.load');
      _favourites.value = const <Recipe>[];
      try {
        await _store.overwrite(<String, dynamic>{'favourites': <Object?>[]});
      } catch (e, st) {
        _onError?.call(e, st, 'my_recipes.recover');
      }
    }
  }

  @override
  Future<void> setFavourite(Recipe recipe, bool favourite) async {
    final List<Recipe> before = _favourites.value;
    final List<Recipe> next = <Recipe>[
      if (favourite) recipe,
      ...before.where((Recipe r) => r.id != recipe.id),
    ];
    if (!favourite && next.length == before.length) return;
    _favourites.value = next;
    try {
      await _store.update((Map<String, dynamic> doc) async {
        doc['favourites'] = next.map((Recipe r) => r.toJson()).toList();
      });
    } catch (_) {
      _favourites.value = before;
      rethrow;
    }
  }

  static List<Recipe> _decode(Map<String, dynamic> doc) {
    final Object? raw = doc['favourites'];
    if (raw is! List) return const <Recipe>[];
    final List<Recipe> out = <Recipe>[];
    for (final Object? entry in raw) {
      try {
        if (entry is Map) out.add(Recipe.fromJson(entry.cast<String, Object?>()));
      } catch (_) {
        // One bad entry is skipped; the rest still load.
      }
    }
    return out;
  }
}

/// Keeps favourites in memory only. The test double for pages and `AppServices`.
class InMemoryMyRecipesRepository implements MyRecipesRepository {
  final ValueNotifier<List<Recipe>> _favourites = ValueNotifier<List<Recipe>>(const <Recipe>[]);

  /// While true, [setFavourite] fails like a full or broken disk.
  bool failWrites = false;

  @override
  ValueListenable<List<Recipe>> get favourites => _favourites;

  @override
  bool isFavourite(String recipeId) => _favourites.value.any((Recipe r) => r.id == recipeId);

  @override
  Future<void> load() async {}

  @override
  Future<void> setFavourite(Recipe recipe, bool favourite) async {
    if (failWrites) throw const FileSystemException('write failed');
    _favourites.value = <Recipe>[
      if (favourite) recipe,
      ..._favourites.value.where((Recipe r) => r.id != recipe.id),
    ];
  }
}
