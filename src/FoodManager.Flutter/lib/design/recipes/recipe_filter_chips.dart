// The My recipes filter row, built the same way as the Shopping List's (`FmCategoryFilterChips`): a
// horizontal, scrollable row of `FmChip`s, "All (N)" first, then one chip per category with its icon and
// a count, shown even when a category is empty. A "Favourites" chip sits next to All.
library;

import 'package:flutter/widgets.dart';

import '../../models/recipe_list_filter.dart';
import '../../models/recipe_category.dart';
import '../core/chip.dart';

class FmRecipeFilterChips extends StatelessWidget {
  const FmRecipeFilterChips({
    required this.categories,
    required this.counts,
    required this.totalCount,
    required this.favouritesCount,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final List<RecipeCategory> categories;

  /// Recipes in each category, by lower-case category name.
  final Map<String, int> counts;
  final int totalCount;
  final int favouritesCount;
  final RecipeListFilter selected;
  final ValueChanged<RecipeListFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        key: const Key('recipes-filters'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: <Widget>[
          FmChip(
            key: const Key('recipes-filter-all'),
            label: 'All ($totalCount)',
            selected: selected.isAll,
            onTap: () => onSelect(const RecipeListFilter.all()),
          ),
          const SizedBox(width: 8),
          FmChip(
            key: const Key('recipes-filter-favourites'),
            label: '❤️ Favourites ($favouritesCount)',
            selected: selected.isFavourites,
            onTap: () => onSelect(const RecipeListFilter.favourites()),
          ),
          for (final RecipeCategory category in categories) ...<Widget>[
            const SizedBox(width: 8),
            FmChip(
              key: Key('recipes-filter-category-${category.name.toLowerCase()}'),
              label: '${category.icon} ${category.name} (${counts[category.name.toLowerCase()] ?? 0})',
              selected: selected.isCategory(category.name),
              onTap: () => onSelect(RecipeListFilter.category(category.name)),
            ),
          ],
        ],
      ),
    );
  }
}
