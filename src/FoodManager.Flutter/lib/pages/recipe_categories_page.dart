import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/recipe_category.dart';
import '../services/recipe_category_service.dart';

/// Where the user manages their recipe categories (the filter chips on My recipes and the choices in the
/// recipe form), laid out like the Shopping List's categories page: add one by name at the top, tap one
/// to change its icon or remove it. A category's name is what its recipes are tagged with, so it is fixed
/// once made. Works with no connection: categories live on the device. Pages bind only: the rules live in
/// [RecipeCategoryService].
class RecipeCategoriesPage extends StatelessWidget {
  const RecipeCategoriesPage({required this.categories, super.key});

  final RecipeCategoryService categories;

  static String addMessage(RecipeCategoryAdd result) => switch (result) {
        RecipeCategoryAdd.added => '',
        RecipeCategoryAdd.empty => 'Give the category a name',
        RecipeCategoryAdd.duplicate => 'You already have a category with that name',
        RecipeCategoryAdd.full => 'That is the most categories you can have. Remove one first',
        RecipeCategoryAdd.badCharacters => 'Use up to ${RecipeCategoryService.maxNameLength} characters and no commas',
      };

  Future<void> _add(BuildContext context, String name) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final RecipeCategoryAdd result = await categories.add(name, defaultRecipeCategoryIcon);
    if (result == RecipeCategoryAdd.added) return;
    messenger.showSnackBar(SnackBar(content: Text(addMessage(result))));
  }

  Future<void> _customize(BuildContext context, RecipeCategory category) {
    return showFmCustomizeCategorySheet(
      context,
      currentName: category.name,
      currentIcon: category.icon,
      currentColor: null,
      showColor: false,
      nameEditable: false,
      // Every paid feature is one subscription, and Recipes is already Premium.
      premium: true,
      onSave: (FmCustomizeCategoryResult result) => unawaited(categories.setIcon(category.name, result.icon)),
      onDelete: () => unawaited(categories.remove(category.name)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) {
          final FmColorScheme colors = context.fmColors;
          return Scaffold(
            backgroundColor: colors.canvas,
            appBar: AppBar(
              backgroundColor: colors.canvas,
              title: Text('Recipe categories', style: TextStyle(color: colors.onSurface)),
            ),
            // The Shopping List's own add bar, at the bottom as it is there, kept above the keyboard.
            bottomNavigationBar: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
              child: SafeArea(child: FmAddCategoryBar(onSubmit: (String name) => unawaited(_add(context, name)))),
            ),
            body: Column(
              children: <Widget>[
                Expanded(
                  child: ValueListenableBuilder<List<RecipeCategory>>(
                    valueListenable: categories.categories,
                    builder: (BuildContext context, List<RecipeCategory> list, Widget? child) {
                      if (list.isEmpty) {
                        return Center(
                          key: const Key('recipe-categories-empty'),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(
                              'No categories yet. Add one above, like "Slow cooker" or "Weeknight".',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant, height: 1.4),
                            ),
                          ),
                        );
                      }
                      return ListView(
                        key: const Key('recipe-categories-list'),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        children: <Widget>[
                          for (final RecipeCategory category in list)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Material(
                                color: colors.surfaceContainerLowest,
                                borderRadius: BorderRadius.circular(16),
                                child: ListTile(
                                  key: Key('recipe-category-${category.name.toLowerCase()}'),
                                  minTileHeight: 56,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  leading: Text(category.icon, style: const TextStyle(fontSize: 24)),
                                  title: Text(
                                    category.name,
                                    style: TextStyle(fontWeight: FontWeight.w600, color: colors.onSurface),
                                  ),
                                  trailing: Icon(Icons.chevron_right, color: colors.outline),
                                  onTap: () => _customize(context, category),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
