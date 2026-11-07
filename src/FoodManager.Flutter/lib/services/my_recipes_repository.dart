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

  /// Recipes the user wrote themselves, most recently saved first. These alone carry [Recipe.method].
  ValueListenable<List<Recipe>> get own;

  bool isOwn(String recipeId);

  /// True when the user has any own recipe or favourite; decides which tab the Recipes tab opens on.
  bool get hasAny;

  /// Adds [recipe] to the user's own recipes, or replaces the one with the same id (an edit, which
  /// keeps its place in the list). Throws if it could not be saved, leaving everything as it was.
  Future<void> saveOwn(Recipe recipe);

  /// Removes an own recipe, and its favourite copy. Throws if it could not be saved.
  Future<void> deleteOwn(String recipeId);

  /// Reads the stored favourites. Never throws; call once when the Recipes tab opens.
  Future<void> load();

  /// Brings this device's copy up to date from the account. Quiet: never throws, and does nothing
  /// when signed out or offline. A local-only implementation has nothing to fetch.
  Future<void> refresh();

  /// Adds or removes [recipe] from the favourites. Throws if it could not be saved, in which case
  /// the favourites are left exactly as they were.
  Future<void> setFavourite(Recipe recipe, bool favourite);

  /// Replaces everything held on this device with [own] and [favourites] (the account's copy,
  /// fetched from the server). Throws if it could not be saved, leaving everything as it was.
  Future<void> replaceAll({required List<Recipe> own, required List<Recipe> favourites});

  /// Forgets everything held on this device (sign-out, account deletion). Never throws.
  Future<void> clearLocal();
}

/// Stores favourites in one JSON file under the app documents directory.
class JsonMyRecipesRepository implements MyRecipesRepository {
  JsonMyRecipesRepository({ErrorReporter? onError})
      : _onError = onError,
        _store = JsonStore(fileName: 'my_recipes.json', seedAssetPath: 'assets/data/my_recipes.json');

  final ErrorReporter? _onError;
  final JsonStore _store;
  final ValueNotifier<List<Recipe>> _favourites = ValueNotifier<List<Recipe>>(const <Recipe>[]);
  final ValueNotifier<List<Recipe>> _own = ValueNotifier<List<Recipe>>(const <Recipe>[]);

  @override
  ValueListenable<List<Recipe>> get favourites => _favourites;

  @override
  ValueListenable<List<Recipe>> get own => _own;

  @override
  bool isFavourite(String recipeId) => _favourites.value.any((Recipe r) => r.id == recipeId);

  @override
  bool isOwn(String recipeId) => _own.value.any((Recipe r) => r.id == recipeId);

  @override
  bool get hasAny => _own.value.isNotEmpty || _favourites.value.isNotEmpty;

  @override
  Future<void> load() async {
    try {
      final Map<String, dynamic> doc = await _store.read();
      _favourites.value = _decode(doc, 'favourites');
      _own.value = _decode(doc, 'own');
    } catch (error, stack) {
      // A file that cannot be read means no favourites, not a broken screen. Report it, then make
      // the file usable again so the next save works.
      _onError?.call(error, stack, 'my_recipes.load');
      _favourites.value = const <Recipe>[];
      _own.value = const <Recipe>[];
      try {
        await _store.overwrite(<String, dynamic>{'favourites': <Object?>[], 'own': <Object?>[]});
      } catch (e, st) {
        _onError?.call(e, st, 'my_recipes.recover');
      }
    }
  }

  @override
  Future<void> refresh() async {}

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

  @override
  Future<void> saveOwn(Recipe recipe) async {
    final List<Recipe> beforeOwn = _own.value;
    final List<Recipe> beforeFav = _favourites.value;
    final int at = beforeOwn.indexWhere((Recipe r) => r.id == recipe.id);
    final List<Recipe> nextOwn = at < 0
        ? <Recipe>[recipe, ...beforeOwn]
        : <Recipe>[...beforeOwn.sublist(0, at), recipe, ...beforeOwn.sublist(at + 1)];
    // A favourite keeps a copy of the facts, so an edit has to reach it too.
    final List<Recipe> nextFav = <Recipe>[for (final Recipe r in beforeFav) r.id == recipe.id ? recipe : r];
    await _persist(nextOwn, nextFav, beforeOwn, beforeFav);
  }

  @override
  Future<void> deleteOwn(String recipeId) async {
    final List<Recipe> beforeOwn = _own.value;
    final List<Recipe> beforeFav = _favourites.value;
    if (!isOwn(recipeId) && !isFavourite(recipeId)) return;
    await _persist(
      beforeOwn.where((Recipe r) => r.id != recipeId).toList(),
      beforeFav.where((Recipe r) => r.id != recipeId).toList(),
      beforeOwn,
      beforeFav,
    );
  }

  @override
  Future<void> replaceAll({required List<Recipe> own, required List<Recipe> favourites}) =>
      _persist(own, favourites, _own.value, _favourites.value);

  @override
  Future<void> clearLocal() async {
    _own.value = const <Recipe>[];
    _favourites.value = const <Recipe>[];
    try {
      await _store.overwrite(<String, dynamic>{'favourites': <Object?>[], 'own': <Object?>[]});
    } catch (error, stack) {
      _onError?.call(error, stack, 'my_recipes.clear');
    }
  }

  Future<void> _persist(
      List<Recipe> nextOwn, List<Recipe> nextFav, List<Recipe> beforeOwn, List<Recipe> beforeFav) async {
    _own.value = nextOwn;
    _favourites.value = nextFav;
    try {
      await _store.update((Map<String, dynamic> doc) async {
        doc['own'] = nextOwn.map((Recipe r) => r.toJson()).toList();
        doc['favourites'] = nextFav.map((Recipe r) => r.toJson()).toList();
      });
    } catch (_) {
      _own.value = beforeOwn;
      _favourites.value = beforeFav;
      rethrow;
    }
  }

  static List<Recipe> _decode(Map<String, dynamic> doc, String key) {
    final Object? raw = doc[key];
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

  final ValueNotifier<List<Recipe>> _own = ValueNotifier<List<Recipe>>(const <Recipe>[]);

  /// While true, writes fail like a full or broken disk.
  bool failWrites = false;

  /// What a failing write throws; a [SocketException] stands for "no connection".
  Object failWith = const FileSystemException('write failed');

  @override
  ValueListenable<List<Recipe>> get favourites => _favourites;

  @override
  ValueListenable<List<Recipe>> get own => _own;

  @override
  bool isOwn(String recipeId) => _own.value.any((Recipe r) => r.id == recipeId);

  @override
  bool get hasAny => _own.value.isNotEmpty || _favourites.value.isNotEmpty;

  @override
  Future<void> saveOwn(Recipe recipe) async {
    if (failWrites) throw failWith;
    final int at = _own.value.indexWhere((Recipe r) => r.id == recipe.id);
    _own.value = at < 0
        ? <Recipe>[recipe, ..._own.value]
        : <Recipe>[..._own.value.sublist(0, at), recipe, ..._own.value.sublist(at + 1)];
    _favourites.value = <Recipe>[for (final Recipe r in _favourites.value) r.id == recipe.id ? recipe : r];
  }

  @override
  Future<void> deleteOwn(String recipeId) async {
    if (failWrites) throw failWith;
    _own.value = _own.value.where((Recipe r) => r.id != recipeId).toList();
    _favourites.value = _favourites.value.where((Recipe r) => r.id != recipeId).toList();
  }

  @override
  bool isFavourite(String recipeId) => _favourites.value.any((Recipe r) => r.id == recipeId);

  @override
  Future<void> load() async {}

  @override
  Future<void> refresh() async {}

  @override
  Future<void> replaceAll({required List<Recipe> own, required List<Recipe> favourites}) async {
    if (failWrites) throw failWith;
    _own.value = own;
    _favourites.value = favourites;
  }

  @override
  Future<void> clearLocal() async {
    _own.value = const <Recipe>[];
    _favourites.value = const <Recipe>[];
  }

  @override
  Future<void> setFavourite(Recipe recipe, bool favourite) async {
    if (failWrites) throw failWith;
    _favourites.value = <Recipe>[
      if (favourite) recipe,
      ..._favourites.value.where((Recipe r) => r.id != recipe.id),
    ];
  }
}
