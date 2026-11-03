import 'error_reporting_service.dart';
import 'page_fetcher.dart';
import 'recipe_import_parser.dart';

/// Why a recipe could not be imported. Each one has its own plain message in the UI.
enum ImportFailure {
  /// What was typed is not a web address we can use.
  invalidAddress,

  /// No connection, a timeout, or the site is having trouble. Worth trying again.
  unavailable,

  /// The site does not allow apps to read its pages (robots.txt, or it refused us).
  blocked,

  /// The page loaded but is not a recipe page, or has no ingredients we can read.
  notARecipe,
}

/// A recipe to check, or the reason there is none.
class ImportResult {
  const ImportResult.found(ImportedRecipe this.recipe) : failure = null;
  const ImportResult.failed(ImportFailure this.failure) : recipe = null;

  final ImportedRecipe? recipe;
  final ImportFailure? failure;
}

/// Imports a recipe from a web address the user pasted (#76, P4e). The phone reads the page itself,
/// like a browser the user pointed at it (see `HttpPageFetcher`), so no recipe page ever passes
/// through our servers, and nothing is kept until the user saves the recipe. Never throws.
class RecipeImporter {
  RecipeImporter({required PageFetcher pages, ErrorReporter? onError})
      : _pages = pages,
        _onError = onError;

  static const int maxAddressLength = 2000;

  final PageFetcher _pages;
  final ErrorReporter? _onError;

  /// What the user typed as an https address: "example.com/r" gets https://, http:// is upgraded,
  /// any fragment is dropped. Null for anything that is not a plain web address.
  static Uri? parseAddress(String typed) {
    final String text = typed.trim();
    if (text.isEmpty || text.length > maxAddressLength || RegExp(r'\s').hasMatch(text)) return null;
    final String withScheme = text.contains('://') ? text : 'https://$text';
    final Uri? uri = Uri.tryParse(withScheme);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) return null;
    if (!uri.host.contains('.') || uri.host.startsWith('.') || uri.host.endsWith('.')) return null;
    if (uri.userInfo.isNotEmpty) return null;
    return uri.replace(scheme: 'https').removeFragment();
  }

  Future<ImportResult> import(String typed) async {
    final Uri? address = parseAddress(typed);
    if (address == null) return const ImportResult.failed(ImportFailure.invalidAddress);
    try {
      final PageResult page = await _pages.fetch(address);
      final String? html = page.html;
      if (html == null) {
        return ImportResult.failed(switch (page.failure!) {
          PageFailure.unavailable => ImportFailure.unavailable,
          PageFailure.blocked => ImportFailure.blocked,
          PageFailure.notFound => ImportFailure.notARecipe,
        });
      }
      final ImportedRecipe? recipe = extractRecipeForImport(html, address);
      return recipe == null ? const ImportResult.failed(ImportFailure.notARecipe) : ImportResult.found(recipe);
    } catch (error, stack) {
      _onError?.call(error, stack, 'recipes.import');
      return const ImportResult.failed(ImportFailure.unavailable);
    }
  }
}
