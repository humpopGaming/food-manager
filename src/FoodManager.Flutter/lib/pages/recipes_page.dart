import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/recipe.dart';
import '../models/recipe_category.dart';
import '../models/recipe_list_filter.dart';
import '../services/directions_fetcher.dart';
import '../services/entitlement_service.dart';
import '../services/error_reporting_service.dart';
import '../services/my_recipes_repository.dart';
import '../services/recipe_category_service.dart';
import '../services/recipe_importer.dart';
import '../services/recipe_to_list_service.dart';
import '../services/recipe_service.dart';
import '../services/settings_service.dart';
import 'coming_soon_page.dart';
import 'recipe_account_gate.dart';
import 'recipe_categories_page.dart';
import 'recipe_form_page.dart';
import 'recipe_import_page.dart';
import 'recipe_detail_page.dart' show RecipeUrlOpener, openInAppBrowser, openRecipeDetail;
import 'page_segments.dart';
import 'recipe_widgets.dart';
import 'recipes_browse_tab.dart';

/// The Recipes root tab (#76). Free users keep the "Go Premium" upsell; Premium users (gated on
/// [Feature.recipes], constitution Principle V) get their own recipes: written, imported from a
/// website, and favourites.
///
/// Browse (a public catalogue) is parked: it appears only when a [source] is given, and the app
/// gives none (decided 2026-10-21: no licence to keep a recipe catalogue). The Browse tab, its
/// server search and the scraper are kept, tested, for if that changes.
class RecipesPage extends StatelessWidget {
  const RecipesPage({
    required this.entitlement,
    this.source,
    required this.settings,
    required this.myRecipes,
    required this.directions,
    this.openUrl = openInAppBrowser,
    this.onError,
    this.gate = RecipeAccountGate.open,
    this.ingredientNames,
    this.importer,
    this.recipeToList,
    this.categories,
    super.key,
  });

  final EntitlementService entitlement;

  /// Where Browse gets recipes; null (the app's choice) means there is no Browse tab.
  final RecipeSource? source;
  final SettingsService settings;

  /// The user's own collection (favourites today). A user who has any lands on My recipes,
  /// otherwise on Browse.
  final MyRecipesRepository myRecipes;
  final DirectionsFetcher directions;
  final RecipeUrlOpener openUrl;
  final ErrorReporter? onError;

  /// Saving a recipe or favourite needs a signed-in account; browsing does not.
  final RecipeAccountGate gate;

  /// Item names offered while typing an ingredient in the recipe form.
  final Future<List<String>> Function()? ingredientNames;

  /// Reads a recipe from a website for "Import from website"; without one that menu item is
  /// shown but switched off.
  final RecipeImporter? importer;

  /// Adds a recipe's ingredients to a Shopping List; without it a recipe has no "Add to shopping list".
  final RecipeToListService? recipeToList;

  /// The user's recipe categories (the filter chips and the form's category choices). Without one the
  /// page keeps its own, starting from the defaults.
  final RecipeCategoryService? categories;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) {
          final FmColorScheme colors = context.fmColors;
          return Scaffold(
            backgroundColor: colors.canvas,
            body: SafeArea(
              child: Column(
                children: <Widget>[
                  const ComingSoonHeader(title: 'Recipes'),
                  Expanded(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: entitlement.isPremiumListenable,
                      builder: (BuildContext context, bool _, Widget? child) {
                        if (!entitlement.has(Feature.recipes)) {
                          return ComingSoonBody(
                            action: GoPremiumButton(entitlement: entitlement),
                            icon: Icons.menu_book,
                            title: 'Your recipes, in one place',
                            message: 'Keep your own recipes, bring them in from any website and turn them into '
                                'shopping lists. Your shopping lists work exactly as they do today.',
                          );
                        }
                        return _RecipesHome(
                          source: source,
                          settings: settings,
                          myRecipes: myRecipes,
                          directions: directions,
                          openUrl: openUrl,
                          onError: onError,
                          gate: gate,
                          ingredientNames: ingredientNames,
                          importer: importer,
                          recipeToList: recipeToList,
                          categories: categories,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RecipesHome extends StatefulWidget {
  const _RecipesHome({
    required this.source,
    required this.settings,
    required this.myRecipes,
    required this.directions,
    required this.openUrl,
    required this.onError,
    required this.gate,
    required this.ingredientNames,
    required this.importer,
    required this.recipeToList,
    required this.categories,
  });

  final RecipeSource? source;
  final SettingsService settings;
  final MyRecipesRepository myRecipes;
  final DirectionsFetcher directions;
  final RecipeUrlOpener openUrl;
  final ErrorReporter? onError;
  final RecipeAccountGate gate;
  final Future<List<String>> Function()? ingredientNames;
  final RecipeImporter? importer;
  final RecipeToListService? recipeToList;
  final RecipeCategoryService? categories;

  @override
  State<_RecipesHome> createState() => _RecipesHomeState();
}

class _RecipesHomeState extends State<_RecipesHome> {
  int _index = 1;

  /// The user's collection is read from the device before the tabs show, so the landing tab is
  /// right on the first frame (it is a quick local read).
  bool _ready = false;

  /// Browse loads from the server, so it is only built once the user has actually looked at it.
  bool _browseVisited = false;

  late final RecipeCategoryService _categories = widget.categories ?? RecipeCategoryService();

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    await widget.myRecipes.load();
    if (!mounted) return;
    setState(() {
      _index = widget.source == null || widget.myRecipes.hasAny ? 0 : 1;
      _browseVisited = _index == 1;
      _ready = true;
    });
  }

  void _select(int index) {
    setState(() {
      _index = index;
      if (index == 1) _browseVisited = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const Center(child: CircularProgressIndicator());
    final RecipeSource? source = widget.source;
    if (source == null) {
      return _MyRecipesTab(
        myRecipes: widget.myRecipes,
        directions: widget.directions,
        settings: widget.settings,
        openUrl: widget.openUrl,
        onError: widget.onError,
        gate: widget.gate,
        ingredientNames: widget.ingredientNames,
        importer: widget.importer,
        recipeToList: widget.recipeToList,
        categories: _categories,
        browseAvailable: false,
      );
    }
    return Column(
      children: <Widget>[
        PageSegments(
          children: <Widget>[
            PageSegment(
              key: const Key('recipes-tab-my'),
              label: 'My recipes',
              selected: _index == 0,
              onTap: () => _select(0),
            ),
            PageSegment(
              key: const Key('recipes-tab-browse'),
              label: 'Browse',
              icon: Icons.auto_awesome,
              selected: _index == 1,
              onTap: () => _select(1),
            ),
          ],
        ),
        Expanded(
          child: IndexedStack(
            index: _index,
            children: <Widget>[
              _MyRecipesTab(
                myRecipes: widget.myRecipes,
                directions: widget.directions,
                settings: widget.settings,
                openUrl: widget.openUrl,
                onError: widget.onError,
                gate: widget.gate,
                ingredientNames: widget.ingredientNames,
                importer: widget.importer,
                recipeToList: widget.recipeToList,
                categories: _categories,
              ),
              if (_browseVisited)
                RecipesBrowseTab(
                  source: source,
                  settings: widget.settings,
                  openUrl: widget.openUrl,
                  myRecipes: widget.myRecipes,
                  directions: widget.directions,
                  onError: widget.onError,
                  gate: widget.gate,
                )
              else
                const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}

/// The user's own collection: the recipes they wrote and their favourites, with a **+** to add one.
/// Stored on the device, so it opens with no connection.
class _MyRecipesTab extends StatelessWidget {
  const _MyRecipesTab({
    required this.myRecipes,
    required this.directions,
    required this.settings,
    required this.openUrl,
    required this.onError,
    required this.gate,
    required this.ingredientNames,
    required this.importer,
    required this.recipeToList,
    required this.categories,
    this.browseAvailable = true,
  });

  final MyRecipesRepository myRecipes;
  final DirectionsFetcher directions;
  final SettingsService settings;
  final RecipeUrlOpener openUrl;
  final ErrorReporter? onError;
  final RecipeAccountGate gate;
  final Future<List<String>> Function()? ingredientNames;

  final RecipeImporter? importer;
  final RecipeToListService? recipeToList;
  final RecipeCategoryService categories;

  /// Whether a Browse tab exists next to this one; only changes the empty-state wording.
  final bool browseAvailable;

  Future<void> _add(BuildContext context) async {
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              key: const Key('recipes-add-new'),
              leading: const Icon(Icons.edit_note),
              title: const Text('New recipe'),
              subtitle: const Text('Write your own'),
              onTap: () => Navigator.of(sheet).pop('new'),
            ),
            ListTile(
              key: const Key('recipes-add-import'),
              enabled: importer != null,
              leading: const Icon(Icons.link),
              title: const Text('Import from website'),
              subtitle: Text(importer != null ? 'Paste a recipe page address' : 'Coming soon'),
              onTap: importer == null ? null : () => Navigator.of(sheet).pop('import'),
            ),
          ],
        ),
      ),
    );
    if ((choice != 'new' && choice != 'import') || !context.mounted) return;
    int cookFor = SettingsService.defaultCookForCount;
    try {
      cookFor = await settings.getCookForCount();
    } catch (e, st) {
      onError?.call(e, st, 'recipes.loadCookFor');
    }
    if (!context.mounted) return;
    final RecipeImporter? reader = importer;
    if (choice == 'import' && reader != null) {
      await Navigator.of(context).push<Recipe>(
        MaterialPageRoute<Recipe>(
          builder: (_) => RecipeImportPage(
            importer: reader,
            myRecipes: myRecipes,
            initialServings: cookFor,
            gate: gate,
            ingredientNames: ingredientNames,
            onError: onError,
            categories: categories,
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push<Recipe>(
      MaterialPageRoute<Recipe>(
        builder: (_) => RecipeFormPage(
          myRecipes: myRecipes,
          initialServings: cookFor,
          gate: gate,
          ingredientNames: ingredientNames,
          onError: onError,
          categories: categories,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Your recipes',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface),
                ),
              ),
              IconButton(
                key: const Key('recipes-manage-categories'),
                tooltip: 'Recipe categories',
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(builder: (_) => RecipeCategoriesPage(categories: categories)),
                ),
                icon: Icon(Icons.label_outline, color: colors.primary),
              ),
              IconButton(
                key: const Key('recipes-add'),
                tooltip: 'Add a recipe',
                onPressed: () => _add(context),
                icon: Icon(Icons.add_circle, color: colors.primary, size: 32),
              ),
            ],
          ),
        ),
        Expanded(
          child: _FilteredMyRecipes(
            myRecipes: myRecipes,
            categories: categories.categories,
            empty: () => _empty(colors),
            section: (BuildContext context, String heading, List<Recipe> recipes, {required bool editable}) =>
                _section(context, colors, heading, recipes, editable: editable),
          ),
        ),
      ],
    );
  }

  Widget _empty(FmColorScheme colors) {
    return Center(
      key: const Key('recipes-my-empty'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.menu_book, size: 40, color: colors.outline),
            const SizedBox(height: 12),
            Text(
              'No recipes yet',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface),
            ),
            const SizedBox(height: 6),
            Text(
              browseAvailable
                  ? 'Tap + to write your own, or tap the heart on a recipe to keep it here. '
                      'Browse for ideas in the meantime.'
                  : 'Tap + to write your own recipe, or bring one in from a website.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _section(
    BuildContext context,
    FmColorScheme colors,
    String heading,
    List<Recipe> recipes, {
    bool editable = false,
  }) {
    return <Widget>[
      Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(
          heading,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.6,
            color: colors.onSurfaceVariant,
          ),
        ),
      ),
      for (final Recipe recipe in recipes)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: RecipeRow(
            recipe: recipe,
            myRecipes: myRecipes,
            onError: onError,
            gate: gate,
            onDoubleTap: editable
                ? () => showRecipeEditSheet(
                      context,
                      recipe: recipe,
                      myRecipes: myRecipes,
                      gate: gate,
                      ingredientNames: ingredientNames,
                      onError: onError,
                      categories: categories,
                    )
                : null,
            onTap: () => openRecipeDetail(
              context,
              recipe: recipe,
              settings: settings,
              openUrl: openUrl,
              myRecipes: myRecipes,
              directions: directions,
              onError: onError,
              gate: gate,
              ingredientNames: ingredientNames,
              recipeToList: recipeToList,
              categories: categories,
            ),
          ),
        ),
    ];
  }
}

/// My recipes with its filter row, the same shape as the Shopping List's: "All (N)", "Favourites (N)",
/// then every category with its count, one chosen at a time. The choice is kept in this widget, so it is
/// forgotten when the tab is left (nothing to persist).
class _FilteredMyRecipes extends StatefulWidget {
  const _FilteredMyRecipes({
    required this.myRecipes,
    required this.categories,
    required this.empty,
    required this.section,
  });

  final MyRecipesRepository myRecipes;
  final ValueListenable<List<RecipeCategory>> categories;
  final Widget Function() empty;
  final List<Widget> Function(BuildContext context, String heading, List<Recipe> recipes, {required bool editable})
      section;

  @override
  State<_FilteredMyRecipes> createState() => _FilteredMyRecipesState();
}

class _FilteredMyRecipesState extends State<_FilteredMyRecipes> {
  RecipeListFilter _filter = const RecipeListFilter.all();

  @override
  Widget build(BuildContext context) {
    final MyRecipesRepository repo = widget.myRecipes;
    final FmColorScheme colors = context.fmColors;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[repo.own, repo.favourites, widget.categories]),
      builder: (BuildContext context, Widget? child) {
        final List<Recipe> own = repo.own.value;
        final List<Recipe> otherFavourites = repo.favourites.value.where((Recipe r) => !repo.isOwn(r.id)).toList();
        if (own.isEmpty && otherFavourites.isEmpty) return widget.empty();

        final List<Recipe> all = <Recipe>[...own, ...otherFavourites];
        final List<RecipeCategory> categories = widget.categories.value;
        // A category that has been removed no longer filters: back to everything.
        final RecipeListFilter filter =
            _filter.category != null && !categories.any((RecipeCategory c) => _filter.isCategory(c.name))
                ? const RecipeListFilter.all()
                : _filter;
        bool shown(Recipe r) => filter.matches(r, isFavourite: repo.isFavourite(r.id));
        final List<Recipe> ownShown = own.where(shown).toList();
        final List<Recipe> favouritesShown = otherFavourites.where(shown).toList();

        return Column(
          children: <Widget>[
            FmRecipeFilterChips(
              categories: categories,
              counts: <String, int>{
                for (final RecipeCategory c in categories) c.name.toLowerCase(): all.where(c.contains).length,
              },
              totalCount: all.length,
              favouritesCount: all.where((Recipe r) => repo.isFavourite(r.id)).length,
              selected: filter,
              onSelect: (RecipeListFilter next) => setState(() => _filter = next),
            ),
            Expanded(
              child: ownShown.isEmpty && favouritesShown.isEmpty
                  ? Center(
                      key: const Key('recipes-filter-none'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              filter.isFavourites ? 'No favourites yet' : 'No recipes in ${filter.category} yet',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: colors.onSurface),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              filter.isFavourites
                                  ? 'Tap the heart on a recipe to keep it here.'
                                  : 'Edit a recipe and tick ${filter.category} to add it.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant, height: 1.4),
                            ),
                            TextButton(
                              key: const Key('recipes-filters-clear'),
                              onPressed: () => setState(() => _filter = const RecipeListFilter.all()),
                              child: const Text('Show all recipes'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView(
                      key: const Key('recipes-my-list'),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      children: <Widget>[
                        if (ownShown.isNotEmpty) ...widget.section(context, 'MY RECIPES', ownShown, editable: true),
                        if (favouritesShown.isNotEmpty)
                          ...widget.section(context, 'FAVOURITES', favouritesShown, editable: false),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}
