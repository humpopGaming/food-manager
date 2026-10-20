import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../design/design.dart';
import '../models/recipe.dart';
import '../services/directions_fetcher.dart';
import '../services/error_reporting_service.dart';
import '../services/my_recipes_repository.dart';
import '../services/settings_service.dart';
import '../models/recipe_scaling.dart';
import 'recipe_account_gate.dart';
import 'recipe_directions_section.dart';
import 'recipe_form_page.dart';
import 'recipe_widgets.dart';

/// Opens a recipe's source page; returns false when it could not be opened. A seam so tests never
/// launch a real browser.
typedef RecipeUrlOpener = Future<bool> Function(Uri url);

/// Opens [url] in an in-app browser tab, so the user stays in the app.
Future<bool> openInAppBrowser(Uri url) => launchUrl(url, mode: LaunchMode.inAppBrowserView);

/// Opens [recipe] scaled to the user's "I usually cook for" count. Shared by Browse and My recipes.
Future<void> openRecipeDetail(
  BuildContext context, {
  required Recipe recipe,
  required SettingsService settings,
  required RecipeUrlOpener openUrl,
  required MyRecipesRepository myRecipes,
  required DirectionsFetcher directions,
  ErrorReporter? onError,
  RecipeAccountGate gate = RecipeAccountGate.open,
  Future<List<String>> Function()? ingredientNames,
}) async {
  int cookFor = SettingsService.defaultCookForCount;
  try {
    cookFor = await settings.getCookForCount();
  } catch (e, st) {
    onError?.call(e, st, 'recipes.loadCookFor');
  }
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => RecipeDetailPage(
        recipe: recipe,
        initialServings: cookFor,
        openUrl: openUrl,
        myRecipes: myRecipes,
        directions: directions,
        onError: onError,
        gate: gate,
        ingredientNames: ingredientNames,
      ),
    ),
  );
}

/// A recipe, with its ingredients scaled to however many people are eating (#76). The scaling is
/// pure arithmetic on the recipe already in hand, so it works with no connection. The method is
/// never stored here: the button opens the source site.
class RecipeDetailPage extends StatefulWidget {
  const RecipeDetailPage({
    required this.recipe,
    required this.initialServings,
    required this.openUrl,
    required this.myRecipes,
    required this.directions,
    this.onError,
    this.gate = RecipeAccountGate.open,
    this.ingredientNames,
    super.key,
  });

  final Recipe recipe;

  /// The "I usually cook for N" count the page opens scaled to.
  final int initialServings;
  final RecipeUrlOpener openUrl;
  final MyRecipesRepository myRecipes;

  /// Fetches the method from the source page when the user asks to see it.
  final DirectionsFetcher directions;
  final ErrorReporter? onError;
  final RecipeAccountGate gate;

  /// Item names offered when editing an own recipe's ingredients.
  final Future<List<String>> Function()? ingredientNames;

  @override
  State<RecipeDetailPage> createState() => _RecipeDetailPageState();
}

class _RecipeDetailPageState extends State<RecipeDetailPage> {
  static const int _maxServings = 24;

  late int _servings = widget.initialServings.clamp(1, _maxServings);

  /// The recipe as shown; an edit replaces it in place.
  late Recipe _recipe = widget.recipe;

  bool get _isOwn => widget.myRecipes.isOwn(_recipe.id);

  Uri? get _sourceUri {
    final Uri? uri = Uri.tryParse(_recipe.sourceUrl ?? '');
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.isNotEmpty ? uri : null;
  }

  Future<void> _viewMethod(Uri uri) async {
    bool opened = false;
    try {
      opened = await widget.openUrl(uri);
    } catch (_) {
      // Nothing to report: the user is told, and can try again.
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't open the recipe site. Check your connection and try again.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(builder: _content),
    );
  }

  Widget _content(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final Recipe recipe = _recipe;
    final Uri? source = _sourceUri;
    final bool scaled = _servings != recipe.servings;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          Stack(
            children: <Widget>[
              RecipePicture(
                imageUrl: recipe.imageUrl,
                size: MediaQuery.sizeOf(context).width,
                height: 220,
                radius: 0,
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      _OverlayButton(
                        child: IconButton(
                          tooltip: 'Back',
                          icon: const Icon(Icons.arrow_back),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (_isOwn)
                            _OverlayButton(
                              child: PopupMenuButton<String>(
                                key: const Key('recipe-own-menu'),
                                tooltip: 'Edit or delete',
                                onSelected: (String choice) => unawaited(choice == 'edit' ? _edit() : _delete()),
                                itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
                                  PopupMenuItem<String>(
                                    key: Key('recipe-own-edit'),
                                    value: 'edit',
                                    child: Text('Edit'),
                                  ),
                                  PopupMenuItem<String>(
                                    key: Key('recipe-own-delete'),
                                    value: 'delete',
                                    child: Text('Delete'),
                                  ),
                                ],
                              ),
                            ),
                          const SizedBox(width: 8),
                          _OverlayButton(
                            child: FavouriteButton(
                              recipe: recipe,
                              myRecipes: widget.myRecipes,
                              onError: widget.onError,
                              gate: widget.gate,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  recipe.title,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: colors.onSurface, height: 1.2),
                ),
                if (recipe.prepMinutes != null || recipe.cookMinutes != null) ...<Widget>[
                  const SizedBox(height: 8),
                  RecipeTimes(recipe: recipe),
                ],
                if (source != null)
                  _sourceLink(colors, source)
                else if (recipe.sourceName != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text('From ${recipe.sourceName}', style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
                ],
                const SizedBox(height: 16),
                _servingsCard(colors, scaled),
                const SizedBox(height: 16),
                _ingredientsCard(colors),
                if (recipe.method != null && recipe.method!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  Text('Method', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface)),
                  const SizedBox(height: 4),
                  Text(
                    recipe.method!,
                    key: const Key('recipe-method'),
                    style: TextStyle(fontSize: 15, color: colors.onSurface, height: 1.45),
                  ),
                ] else if (source != null) ...<Widget>[
                  const SizedBox(height: 16),
                  RecipeDirectionsSection(
                    sourceUrl: source,
                    siteName: recipe.sourceName ?? source.host,
                    fetcher: widget.directions,
                    originalServings: recipe.servings,
                    isScaled: scaled,
                  ),
                ],
                if (recipe.notes != null && recipe.notes!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  Text('Notes', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface)),
                  const SizedBox(height: 4),
                  Text(recipe.notes!, style: TextStyle(fontSize: 15, color: colors.onSurface, height: 1.45)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _edit() async {
    final Recipe? saved = await Navigator.of(context).push<Recipe>(
      MaterialPageRoute<Recipe>(
        builder: (_) => RecipeFormPage(
          myRecipes: widget.myRecipes,
          existing: _recipe,
          gate: widget.gate,
          ingredientNames: widget.ingredientNames,
          onError: widget.onError,
        ),
      ),
    );
    if (saved != null && mounted) setState(() => _recipe = saved);
  }

  Future<void> _delete() async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        key: const Key('recipe-delete-dialog'),
        title: const Text('Delete this recipe?'),
        content: Text('"${_recipe.title}" will be removed from My recipes.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(
            key: const Key('recipe-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Delete', style: TextStyle(color: context.fmColors.red)),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await widget.myRecipes.deleteOwn(_recipe.id);
    } catch (e, st) {
      if (e is! SocketException && e is! TimeoutException) widget.onError?.call(e, st, 'recipes.deleteOwn');
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't delete the recipe. Please try again.")));
      return;
    }
    navigator.pop();
  }

  /// Where the recipe came from, as a link showing the site's address ("bbcgoodfood.com"). Tapping
  /// opens the original page in the in-app browser. At least 48dp tall to tap.
  Widget _sourceLink(FmColorScheme colors, Uri source) {
    final String address = source.host.startsWith('www.') ? source.host.substring(4) : source.host;
    return Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        key: const Key('recipe-source-link'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _viewMethod(source),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: Text(
                  address,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                    decoration: TextDecoration.underline,
                    decorationColor: colors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.open_in_new, size: 16, color: colors.primary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _servingsCard(FmColorScheme colors, bool scaled) {
    final Recipe recipe = _recipe;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: FmShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Cooking for',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.onSurface),
                ),
              ),
              IconButton(
                key: const Key('recipe-servings-dec'),
                tooltip: 'Fewer servings',
                onPressed: _servings > 1 ? () => setState(() => _servings--) : null,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 32,
                child: Text(
                  '$_servings',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface),
                ),
              ),
              IconButton(
                key: const Key('recipe-servings-inc'),
                tooltip: 'More servings',
                onPressed: _servings < _maxServings ? () => setState(() => _servings++) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          if (scaled)
            Container(
              key: const Key('recipe-scale-banner'),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Scaled for $_servings · original serves ${recipe.servings}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.onSurface),
                    ),
                  ),
                  TextButton(
                    key: const Key('recipe-scale-reset'),
                    onPressed: () => setState(() => _servings = recipe.servings),
                    child: const Text('Reset to original'),
                  ),
                ],
              ),
            )
          else
            Text('Serves ${recipe.servings}', style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
          if (scaled && scaleNeedsTasteNote(fromServings: recipe.servings, toServings: _servings))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                "Salt, spices and raising agents don't always scale in a straight line: add less, then taste. "
                'Cooking times and pan size may change too.',
                key: const Key('recipe-scale-note'),
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant, height: 1.4),
              ),
            ),
        ],
      ),
    );
  }

  Widget _ingredientsCard(FmColorScheme colors) {
    final Recipe recipe = _recipe;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: FmShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Ingredients', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface)),
          const SizedBox(height: 8),
          for (int i = 0; i < recipe.ingredients.length; i++) _ingredientRow(colors, i, recipe.ingredients[i]),
        ],
      ),
    );
  }

  Widget _ingredientRow(FmColorScheme colors, int index, RecipeIngredient ingredient) {
    final int from = _recipe.servings;
    final String amount = ingredient.amountText(fromServings: from, toServings: _servings);
    final bool scaled = ingredient.isScaled(fromServings: from, toServings: _servings);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (amount.isNotEmpty) ...<Widget>[
            // Scaled amounts are marked with a wash behind them and heavier type: emphasis by
            // weight, not colour (DESIGN.md).
            Container(
              key: scaled ? Key('recipe-scaled-amount-$index') : null,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration:
                  scaled ? BoxDecoration(color: colors.surfaceContainer, borderRadius: BorderRadius.circular(6)) : null,
              child: Text(
                amount,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: scaled ? FontWeight.w800 : FontWeight.w600,
                  color: colors.onSurface,
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(ingredient.name, style: TextStyle(fontSize: 15, color: colors.onSurface, height: 1.3)),
            ),
          ),
        ],
      ),
    );
  }
}

/// A 48dp round button laid over the recipe picture, readable on any photo.
class _OverlayButton extends StatelessWidget {
  const _OverlayButton({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.9), shape: BoxShape.circle),
      child: child,
    );
  }
}
