import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/recipe.dart';
import 'error_reporting_service.dart';
import 'my_recipes_repository.dart';
import 'recipe_api_client.dart';

/// The user needs to be signed in for this; the pages already ask before they get here.
class RecipeSignInRequired implements Exception {
  const RecipeSignInRequired();

  @override
  String toString() => 'RecipeSignInRequired';
}

/// The user's own recipes and favourites, kept on their account (#76). The server is the source of
/// truth; [_local] is a copy so the lists open at once and still show with no connection.
///
/// Every change goes to the server first and only then to the copy, so a failure (no connection, a
/// timeout, a rejection) throws and leaves everything as it was. Reading is quiet: [refresh] never
/// throws, and on a failure the copy simply stays.
class HttpMyRecipesRepository implements MyRecipesRepository {
  HttpMyRecipesRepository({
    required RecipeApiClient client,
    required Future<String?> Function() sessionToken,
    required MyRecipesRepository local,
    ErrorReporter? onError,
  })  : _client = client,
        _sessionToken = sessionToken,
        _local = local,
        _onError = onError;

  final RecipeApiClient _client;
  final Future<String?> Function() _sessionToken;
  final MyRecipesRepository _local;
  final ErrorReporter? _onError;

  @override
  ValueListenable<List<Recipe>> get favourites => _local.favourites;

  @override
  ValueListenable<List<Recipe>> get own => _local.own;

  @override
  bool isFavourite(String recipeId) => _local.isFavourite(recipeId);

  @override
  bool isOwn(String recipeId) => _local.isOwn(recipeId);

  @override
  bool get hasAny => _local.hasAny;

  /// Shows the copy straight away, then brings it up to date from the account in the background.
  @override
  Future<void> load() async {
    await _local.load();
    unawaited(refresh());
  }

  /// Fetches the account's recipes and favourites and replaces the copy. Does nothing when signed
  /// out; never throws, and leaves the copy alone if the server cannot be reached.
  @override
  Future<void> refresh() async {
    try {
      final String? token = await _sessionToken();
      if (token == null || token.isEmpty) return;
      final Object? json = await _client.send('GET', '/users/me/recipes', bearer: token);
      final Map<String, Object?> map = (json as Map<Object?, Object?>).cast<String, Object?>();
      await _local.replaceAll(own: _decode(map['own']), favourites: _decode(map['favourites']));
    } catch (error, stack) {
      _reportUnlessOffline(error, stack, 'my_recipes.refresh');
    }
  }

  @override
  Future<void> saveOwn(Recipe recipe) async {
    final String token = await _requireToken();
    await _client.send('PUT', '/users/me/recipes/${Uri.encodeComponent(recipe.id)}',
        body: recipe.toJson(), bearer: token);
    await _local.saveOwn(recipe);
  }

  @override
  Future<void> deleteOwn(String recipeId) async {
    final String token = await _requireToken();
    await _client.send('DELETE', '/users/me/recipes/${Uri.encodeComponent(recipeId)}', bearer: token);
    await _local.deleteOwn(recipeId);
  }

  @override
  Future<void> setFavourite(Recipe recipe, bool favourite) async {
    final String token = await _requireToken();
    final String path = '/users/me/favourite-recipes/${Uri.encodeComponent(recipe.id)}';
    if (favourite) {
      await _client.send('PUT', path, body: recipe.toJson(), bearer: token);
    } else {
      await _client.send('DELETE', path, bearer: token);
    }
    await _local.setFavourite(recipe, favourite);
  }

  @override
  Future<void> replaceAll({required List<Recipe> own, required List<Recipe> favourites}) =>
      _local.replaceAll(own: own, favourites: favourites);

  @override
  Future<void> clearLocal() => _local.clearLocal();

  Future<String> _requireToken() async {
    final String? token = await _sessionToken();
    if (token == null || token.isEmpty) throw const RecipeSignInRequired();
    return token;
  }

  List<Recipe> _decode(Object? raw) {
    if (raw is! List) return const <Recipe>[];
    final List<Recipe> out = <Recipe>[];
    for (final Object? entry in raw) {
      try {
        if (entry is Map) out.add(Recipe.fromJson(entry.cast<String, Object?>()));
      } catch (_) {
        // One unreadable recipe is skipped; the rest still show.
      }
    }
    return out;
  }

  void _reportUnlessOffline(Object error, StackTrace stack, String area) {
    if (error is SocketException || error is TimeoutException || error is HttpException) return;
    // A 401 just means this device's session ended; signing in again fixes it, nothing to report.
    if (error is RecipeApiException && error.statusCode == 401) return;
    _onError?.call(error, stack, area);
  }
}
