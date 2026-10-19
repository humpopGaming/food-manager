import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/recipe.dart';
import '../models/recipe_filters.dart';
import '../services/error_reporting_service.dart';
import '../services/recipe_service.dart';
import '../services/settings_service.dart';
import 'recipe_detail_page.dart';
import 'recipe_widgets.dart';

/// Browse (#76): live search over the recipe index, two filter groups, and a lazily paged list.
/// Needs a connection; when the server cannot be reached it says so plainly with a Retry and the
/// recipes already loaded stay on screen.
class RecipesBrowseTab extends StatefulWidget {
  const RecipesBrowseTab({
    required this.source,
    required this.settings,
    required this.openUrl,
    this.onError,
    super.key,
  });

  final RecipeSource source;
  final SettingsService settings;
  final RecipeUrlOpener openUrl;
  final ErrorReporter? onError;

  @override
  State<RecipesBrowseTab> createState() => _RecipesBrowseTabState();
}

class _RecipesBrowseTabState extends State<RecipesBrowseTab> {
  static const int _pageSize = 10;

  /// How close to the end of the list (in logical pixels) before the next page is requested.
  static const double _loadMoreThreshold = 300;

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  Timer? _debounce;

  RecipeFilters _filters = const RecipeFilters();
  String _query = '';
  final List<Recipe> _recipes = <Recipe>[];
  int _nextPage = 0;
  bool _hasMore = false;
  bool _filtersLoaded = false;
  bool _loading = false;

  /// The first page could not be loaded (nothing to show but the message).
  bool _firstPageFailed = false;

  /// A later page could not be loaded (the list stays, a retry row sits at its end).
  bool _laterPageFailed = false;

  /// Bumped on every new search so a slow, superseded response is thrown away.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_init());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    RecipeFilters stored = const RecipeFilters();
    try {
      stored = await widget.settings.getRecipeFilters();
    } catch (e, st) {
      widget.onError?.call(e, st, 'recipes.loadFilters');
    }
    if (!mounted) return;
    setState(() {
      _filters = stored;
      _filtersLoaded = true;
    });
    await _search();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - _loadMoreThreshold) {
      unawaited(_loadMore());
    }
  }

  /// Starts again from page one with the current query and filters.
  Future<void> _search() async {
    final int generation = ++_generation;
    setState(() {
      _recipes.clear();
      _nextPage = 0;
      _hasMore = false;
      _firstPageFailed = false;
      _laterPageFailed = false;
      _loading = true;
    });
    await _fetch(generation);
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore || _firstPageFailed || _laterPageFailed) return;
    setState(() => _loading = true);
    await _fetch(_generation);
  }

  Future<void> _retryLater() async {
    setState(() {
      _laterPageFailed = false;
      _loading = true;
    });
    await _fetch(_generation);
  }

  Future<void> _fetch(int generation) async {
    try {
      final RecipePage page = await widget.source.search(
        query: _query,
        filters: _filters,
        page: _nextPage,
        pageSize: _pageSize,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _recipes.addAll(page.recipes);
        _nextPage++;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (e, st) {
      // A lost connection is expected and is not reported; anything else is.
      if (e is! RecipeSourceUnavailable && e is! SocketException && e is! TimeoutException) {
        widget.onError?.call(e, st, 'recipes.search');
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        if (_recipes.isEmpty) {
          _firstPageFailed = true;
        } else {
          _laterPageFailed = true;
        }
      });
    }
  }

  void _onQueryChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final String trimmed = text.trim();
      if (trimmed == _query) return;
      _query = trimmed;
      unawaited(_search());
    });
  }

  void _setFilters(RecipeFilters next) {
    setState(() => _filters = next);
    unawaited(_saveFilters(next));
    unawaited(_search());
  }

  Future<void> _saveFilters(RecipeFilters filters) async {
    try {
      await widget.settings.setRecipeFilters(filters);
    } catch (e, st) {
      widget.onError?.call(e, st, 'recipes.saveFilters');
    }
  }

  Future<void> _open(Recipe recipe) async {
    int cookFor = SettingsService.defaultCookForCount;
    try {
      cookFor = await widget.settings.getCookForCount();
    } catch (e, st) {
      widget.onError?.call(e, st, 'recipes.loadCookFor');
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => RecipeDetailPage(recipe: recipe, initialServings: cookFor, openUrl: widget.openUrl),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_filtersLoaded) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      children: <Widget>[
        _searchField(context),
        _filterBlock(context),
        Expanded(child: _body(context)),
      ],
    );
  }

  Widget _searchField(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: TextField(
        key: const Key('recipes-search'),
        controller: _searchCtrl,
        onChanged: (String text) {
          setState(() {});
          _onQueryChanged(text);
        },
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 15, color: colors.onSurface),
        decoration: InputDecoration(
          hintText: 'Search recipe title or ingredient',
          hintStyle: TextStyle(color: colors.outline),
          prefixIcon: Icon(Icons.search, color: colors.onSurfaceVariant),
          suffixIcon: _searchCtrl.text.isEmpty
              ? null
              : IconButton(
                  key: const Key('recipes-search-clear'),
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() {});
                    _onQueryChanged('');
                  },
                ),
          filled: true,
          fillColor: colors.surfaceContainerLowest,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        ),
      ),
    );
  }

  Widget _filterBlock(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (!_filters.isEmpty)
          InkWell(
            key: const Key('recipes-filter-summary'),
            onTap: () => _setFilters(const RecipeFilters()),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: <Widget>[
                    Container(
                      key: const Key('recipes-filter-count-badge'),
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
                      child: Text(
                        '${_filters.count}',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: colors.onPrimary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_filters.count} ${_filters.count == 1 ? 'filter' : 'filters'} on · Clear',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: colors.primary),
                    ),
                  ],
                ),
              ),
            ),
          ),
        _chipRow(
          colors,
          label: 'Main ingredient',
          options: RecipeFilters.mainIngredientOptions,
          selected: _filters.mainIngredients,
          keyPrefix: 'recipe-filter-main-',
          onToggle: (String v) => _setFilters(_filters.toggledMain(v)),
        ),
        _chipRow(
          colors,
          label: 'Diet',
          options: RecipeFilters.dietOptions,
          selected: _filters.diets,
          keyPrefix: 'recipe-filter-diet-',
          onToggle: (String v) => _setFilters(_filters.toggledDiet(v)),
        ),
      ],
    );
  }

  Widget _chipRow(
    FmColorScheme colors, {
    required String label,
    required List<String> options,
    required Set<String> selected,
    required String keyPrefix,
    required void Function(String) onToggle,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            label.toUpperCase(),
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.6, color: colors.onSurfaceVariant),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: options.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (BuildContext context, int i) {
              final String option = options[i];
              final bool on = selected.contains(option);
              return Center(
                child: FilterChip(
                  key: Key('$keyPrefix$option'),
                  label: Text(RecipeFilters.labelFor(option)),
                  selected: on,
                  onSelected: (_) => onToggle(option),
                  showCheckmark: true,
                  checkmarkColor: colors.onPrimary,
                  selectedColor: colors.primary,
                  backgroundColor: colors.surfaceContainerLowest,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: on ? colors.onPrimary : colors.onSurfaceVariant,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context) {
    if (_loading && _recipes.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_firstPageFailed) return _offlineMessage(context);
    if (_recipes.isEmpty) return _noResults(context);

    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      itemCount: _recipes.length + 1,
      itemBuilder: (BuildContext context, int i) {
        if (i < _recipes.length) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _RecipeRow(recipe: _recipes[i], onTap: () => _open(_recipes[i])),
          );
        }
        // The footer: a spinner while the next page loads, or a retry in place if it failed.
        if (_laterPageFailed) {
          return Center(
            child: TextButton(
              key: const Key('recipes-page-retry'),
              onPressed: _retryLater,
              child: const Text("Couldn't load more recipes. Retry"),
            ),
          );
        }
        return SizedBox(
          height: 48,
          child: _loading ? const Center(child: CircularProgressIndicator()) : null,
        );
      },
    );
  }

  Widget _offlineMessage(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Center(
      key: const Key('recipes-offline'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.cloud_off, size: 40, color: colors.outline),
            const SizedBox(height: 12),
            Text(
              "Can't reach recipes",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface),
            ),
            const SizedBox(height: 6),
            Text(
              'Browsing recipes needs a connection. Check yours and try again. Your shopping lists are not affected.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 16),
            FilledButton(key: const Key('recipes-retry'), onPressed: _search, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }

  Widget _noResults(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final bool filtersOn = !_filters.isEmpty;
    final String title = _query.isNotEmpty && !filtersOn ? 'No recipes match "$_query"' : 'No recipes match';
    final String detail = filtersOn
        ? 'Filters on: ${_filters.describe()}${_query.isNotEmpty ? ' and "$_query"' : ''}'
        : 'Try fewer or different words.';
    return Center(
      key: const Key('recipes-no-results'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.search_off, size: 40, color: colors.outline),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface),
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant, height: 1.4),
            ),
            if (filtersOn) ...<Widget>[
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('recipes-filters-clear-empty'),
                onPressed: () => _setFilters(const RecipeFilters()),
                child: const Text('Clear filters'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One Browse row: picture (a placeholder when there is none), name, prep and cook time, and the
/// favourite heart, which is inert until My recipes arrives (P4b).
class _RecipeRow extends StatelessWidget {
  const _RecipeRow({required this.recipe, required this.onTap});

  final Recipe recipe;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Material(
      key: Key('recipe-row-${recipe.id}'),
      color: colors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: <Widget>[
              RecipePicture(imageUrl: recipe.imageUrl, size: 72, radius: 12),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      recipe.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: colors.onSurface),
                    ),
                    if (recipe.prepMinutes != null || recipe.cookMinutes != null) ...<Widget>[
                      const SizedBox(height: 4),
                      RecipeTimes(recipe: recipe),
                    ],
                  ],
                ),
              ),
              const IconButton(
                tooltip: 'Favourite',
                onPressed: null,
                icon: Icon(Icons.favorite_border),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
