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
    final RecipeCategoryAdd result = await categories.add(fmTitleCase(name), defaultRecipeCategoryIcon);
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
            // The Shopping List's own add bar (without the quantity), at the bottom as it is there, above the keyboard.
            bottomNavigationBar: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
              child: SafeArea(
                child: FmAddItemBar(
                  showQuantity: false,
                  hintText: 'Add category (e.g. Slow cooker)...',
                  maxLength: RecipeCategoryService.maxNameLength,
                  onSubmit: (String name, int _, {required bool viaKeyboard}) => unawaited(_add(context, name)),
                ),
              ),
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
                        padding: context.fmDense(const EdgeInsets.fromLTRB(16, 4, 16, 16)),
                        children: <Widget>[
                          Padding(
                            padding: context.fmDense(const EdgeInsets.only(bottom: 10)),
                            child: Text(
                              'Press and hold a category to change its icon or remove it.',
                              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                            ),
                          ),
                          for (final RecipeCategory category in list)
                            Padding(
                              padding: context.fmDense(const EdgeInsets.only(bottom: 8)),
                              child: Semantics(
                                hint: 'Press and hold to edit',
                                child: FmHoldRadiate(
                                  key: Key('recipe-category-${category.name.toLowerCase()}'),
                                  borderRadius: BorderRadius.circular(16),
                                  onTriggered: () => _customize(context, category),
                                  child: Container(
                                    height: 56,
                                    padding: const EdgeInsets.symmetric(horizontal: 16),
                                    decoration: BoxDecoration(
                                      color: colors.surfaceContainerLowest,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Text(category.icon, style: const TextStyle(fontSize: 24)),
                                        const SizedBox(width: 16),
                                        Expanded(
                                          child: Text(
                                            category.name,
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w600,
                                              color: colors.onSurface,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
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
