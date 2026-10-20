import 'dart:async';
import 'dart:io';

import '../models/recipe.dart';
import '../models/recipe_filters.dart';
import 'error_reporting_service.dart';
import 'recipe_api_client.dart';
import 'recipe_service.dart';

/// Browse over the server's curated index (`GET /recipes`, `GET /recipes/{id}`); no sign-in needed.
/// Anything that stops the answer arriving (no connection, a timeout, a server error, an unreadable
/// reply) becomes [RecipeSourceUnavailable], which the UI answers with a plain message and Retry.
class HttpRecipeSource implements RecipeSource {
  HttpRecipeSource({required RecipeApiClient client, ErrorReporter? onError})
      : _client = client,
        _onError = onError;

  final RecipeApiClient _client;
  final ErrorReporter? _onError;

  @override
  Future<RecipePage> search({
    String query = '',
    RecipeFilters filters = const RecipeFilters(),
    int page = 0,
    int pageSize = 10,
  }) async {
    final Map<String, String> params = <String, String>{
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (filters.mainIngredients.isNotEmpty) 'main': (filters.mainIngredients.toList()..sort()).join(','),
      if (filters.diets.isNotEmpty) 'diet': (filters.diets.toList()..sort()).join(','),
      'page': '$page',
      'pageSize': '$pageSize',
    };
    final String path = Uri(path: '/recipes', queryParameters: params).toString();
    final Object? json = await _guard('recipes.search', () => _client.send('GET', path));
    try {
      final Map<String, Object?> map = (json as Map<Object?, Object?>).cast<String, Object?>();
      final List<Recipe> recipes = ((map['recipes'] as List<Object?>?) ?? const <Object?>[])
          .map((Object? e) => Recipe.fromJson((e as Map<Object?, Object?>).cast<String, Object?>()))
          .toList();
      return RecipePage(recipes: recipes, hasMore: (map['hasMore'] as bool?) ?? false);
    } catch (error, stack) {
      _onError?.call(error, stack, 'recipes.search.parse');
      throw const RecipeSourceUnavailable();
    }
  }

  @override
  Future<Recipe?> get(String id) async {
    final Object? json = await _guard(
      'recipes.get',
      () => _client.send('GET', '/recipes/${Uri.encodeComponent(id)}'),
      notFoundIsNull: true,
    );
    if (json == null) return null;
    try {
      return Recipe.fromJson((json as Map<Object?, Object?>).cast<String, Object?>());
    } catch (error, stack) {
      _onError?.call(error, stack, 'recipes.get.parse');
      throw const RecipeSourceUnavailable();
    }
  }

  Future<Object?> _guard(String area, Future<Object?> Function() call, {bool notFoundIsNull = false}) async {
    try {
      return await call();
    } on RecipeApiException catch (e) {
      if (notFoundIsNull && e.statusCode == 404) return null;
      // A server fault is worth knowing about; a client mistake (4xx) would be a bug in the app.
      _onError?.call(e, StackTrace.current, area);
      throw const RecipeSourceUnavailable();
    } on SocketException {
      throw const RecipeSourceUnavailable();
    } on TimeoutException {
      throw const RecipeSourceUnavailable();
    } on HttpException {
      throw const RecipeSourceUnavailable();
    } on HandshakeException catch (e, st) {
      _onError?.call(e, st, area);
      throw const RecipeSourceUnavailable();
    } on FormatException catch (e, st) {
      _onError?.call(e, st, '$area.parse');
      throw const RecipeSourceUnavailable();
    }
  }
}
