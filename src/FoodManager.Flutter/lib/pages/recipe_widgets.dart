import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/recipe.dart';
import '../services/error_reporting_service.dart';
import '../services/my_recipes_repository.dart';
import 'recipe_account_gate.dart';

/// "Prep 20 min" and "Cook 35 min", each shown only when known.
class RecipeTimes extends StatelessWidget {
  const RecipeTimes({required this.recipe, super.key});

  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final TextStyle style = TextStyle(fontSize: 13, color: colors.onSurfaceVariant);
    return Wrap(
      spacing: 12,
      runSpacing: 2,
      children: <Widget>[
        if (recipe.prepMinutes != null) Text('Prep ${recipe.prepMinutes} min', style: style),
        if (recipe.cookMinutes != null) Text('Cook ${recipe.cookMinutes} min', style: style),
      ],
    );
  }
}

/// A recipe picture, or a quiet placeholder when there is none or it cannot be loaded (a slow or
/// missing connection never breaks a row).
class RecipePicture extends StatelessWidget {
  const RecipePicture({required this.imageUrl, required this.size, required this.radius, this.height, super.key});

  final String? imageUrl;
  final double size;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final Widget placeholder = Container(
      width: size,
      height: height ?? size,
      alignment: Alignment.center,
      color: colors.surfaceContainer,
      child: Icon(Icons.restaurant_menu, size: size * 0.4, color: colors.outline),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: imageUrl == null
          ? placeholder
          : Image.network(
              imageUrl!,
              width: size,
              height: height ?? size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder,
              loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? progress) =>
                  progress == null ? child : placeholder,
            ),
    );
  }
}

/// The favourite heart. Filled when [recipe] is a favourite; one tap adds or removes it. Saving
/// is local, so it works with no connection; if the save itself fails the heart stays as it was and
/// the user is told.
class FavouriteButton extends StatelessWidget {
  const FavouriteButton({
    required this.recipe,
    required this.myRecipes,
    this.onError,
    this.gate = RecipeAccountGate.open,
    super.key,
  });

  final Recipe recipe;
  final MyRecipesRepository myRecipes;
  final ErrorReporter? onError;

  /// Adding a favourite needs a signed-in account; removing one never does.
  final RecipeAccountGate gate;

  Future<void> _toggle(BuildContext context, bool isFavourite) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    if (!isFavourite && !await gate.ensureSignedIn(context, what: 'keep favourites')) return;
    try {
      await myRecipes.setFavourite(recipe, !isFavourite);
    } catch (e, st) {
      if (e is! SocketException && e is! TimeoutException) onError?.call(e, st, 'recipes.favourite');
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't save your favourite. Please try again.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return ValueListenableBuilder<List<Recipe>>(
      valueListenable: myRecipes.favourites,
      builder: (BuildContext context, List<Recipe> favourites, Widget? child) {
        final bool isFavourite = favourites.any((Recipe r) => r.id == recipe.id);
        return IconButton(
          key: Key('recipe-favourite-${recipe.id}'),
          tooltip: isFavourite ? 'Remove from favourites' : 'Add to favourites',
          onPressed: () => unawaited(_toggle(context, isFavourite)),
          // Primary carries the affirmative action (DESIGN.md); the clay red is for Delete only.
          icon: Icon(isFavourite ? Icons.favorite : Icons.favorite_border, color: isFavourite ? colors.primary : null),
        );
      },
    );
  }
}

/// One recipe in a list (Browse or My recipes): picture (a placeholder when there is none), name,
/// prep and cook time, and the favourite heart.
///
/// With [onDoubleTap] (the user's own recipes) a double-tap opens the edit drawer, as it does on a
/// Shopping List Item. A plain tap then waits a short 220ms (the Shopping List's own window) to tell
/// the two apart; without it a tap opens at once.
class RecipeRow extends StatefulWidget {
  const RecipeRow({
    required this.recipe,
    required this.myRecipes,
    required this.onTap,
    this.onDoubleTap,
    this.onError,
    this.gate = RecipeAccountGate.open,
    super.key,
  });

  final Recipe recipe;
  final MyRecipesRepository myRecipes;
  final VoidCallback onTap;
  final VoidCallback? onDoubleTap;
  final ErrorReporter? onError;
  final RecipeAccountGate gate;

  @override
  State<RecipeRow> createState() => _RecipeRowState();
}

class _RecipeRowState extends State<RecipeRow> {
  static const Duration _doubleTapWindow = Duration(milliseconds: 220);

  Timer? _pendingTap;

  @override
  void dispose() {
    _pendingTap?.cancel();
    super.dispose();
  }

  void _handleTap() {
    if (widget.onDoubleTap == null) {
      widget.onTap();
      return;
    }
    if (_pendingTap != null) {
      _pendingTap!.cancel();
      _pendingTap = null;
      widget.onDoubleTap!();
      return;
    }
    _pendingTap = Timer(_doubleTapWindow, () {
      _pendingTap = null;
      widget.onTap();
    });
  }

  @override
  Widget build(BuildContext context) {
    final Recipe recipe = widget.recipe;
    final FmColorScheme colors = context.fmColors;
    return Material(
      key: Key('recipe-row-${recipe.id}'),
      color: colors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _handleTap,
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
              FavouriteButton(recipe: recipe, myRecipes: widget.myRecipes, onError: widget.onError, gate: widget.gate),
            ],
          ),
        ),
      ),
    );
  }
}
