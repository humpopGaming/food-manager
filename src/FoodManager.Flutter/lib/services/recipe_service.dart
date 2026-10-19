import '../models/recipe.dart';
import '../models/recipe_filters.dart';

/// One page of Browse results. [hasMore] says whether asking for the next page can return more.
class RecipePage {
  const RecipePage({required this.recipes, required this.hasMore});

  final List<Recipe> recipes;
  final bool hasMore;
}

/// The recipe server cannot be reached (no connection, a timeout, a server error). Premium recipe
/// features need a connection, so the UI answers this with a plain message and a Retry, never a
/// broken screen (constitution Principle V). Not an error worth reporting.
class RecipeSourceUnavailable implements Exception {
  const RecipeSourceUnavailable([this.message = 'Recipes are unavailable right now.']);

  final String message;

  @override
  String toString() => 'RecipeSourceUnavailable: $message';
}

/// Where Browse gets its recipes. P4a serves a fake; P4c's HTTP client implements this same
/// interface against the server's live search.
abstract class RecipeSource {
  /// One page of recipes, 0-based. [query] is matched against titles and ingredients (every word
  /// must match); [filters] narrow it further. Throws [RecipeSourceUnavailable] when it cannot be
  /// reached.
  Future<RecipePage> search({
    String query = '',
    RecipeFilters filters = const RecipeFilters(),
    int page = 0,
    int pageSize = 10,
  });

  /// One recipe by id, or null when it does not exist. Throws [RecipeSourceUnavailable] likewise.
  Future<Recipe?> get(String id);
}
