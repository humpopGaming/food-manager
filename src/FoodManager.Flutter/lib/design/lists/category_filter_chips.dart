// App redesign (Stitch, spec 014): the Shopping List screen's filter row —
// "All (N)" plus one chip per category with an icon + item count (e.g.
// "🥦 Produce (4)"), read directly from the "Shopping List - Sprout
// Market" Stitch screen (2026-09-14). New functionality, not just new
// visuals: the app previously had no way to filter the list by category
// (see specs/014-mvp-polish/tasks.md, gap analysis for this screen).
//
// Built on the existing generic `FmChip` (core/chip.dart) rather than a new
// pill primitive — this is exactly the "compose the existing primitive"
// case the redesign's component-library guidance calls for.
library;

import 'package:flutter/widgets.dart';

import '../../models/category.dart';
import '../core/chip.dart';
import '../list/category_header.dart' show categoryIconFor;
import 'category_filter.dart' show CategoryFilter;

/// The horizontal, scrollable row of category filter chips shown under the
/// Shopping List screen's app bar. `null` in [selected]/[onSelect] means
/// "All".
class FmCategoryFilterChips extends StatelessWidget {
  const FmCategoryFilterChips({
    required this.categories,
    required this.counts,
    required this.totalCount,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final List<Category> categories;

  /// Active (unchecked) item count per category id.
  final Map<String, int> counts;

  /// Active (unchecked) item count across every category — the "All" chip.
  final int totalCount;

  final CategoryFilter selected;
  final ValueChanged<CategoryFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    // 48dp row (bug #12, 2026-09-26 QA pass — was 32, under Android's 48dp
    // minimum tap target): `FmChip` itself now decouples its visible pill
    // (fixed at `FmSpacing.chipHeight`, centered) from however much cross-
    // axis height the surrounding row's `ListView` forces on it, so the
    // pill still renders at its intended 24px regardless of this row's
    // height.
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          FmChip(
            label: 'All ($totalCount)',
            selected: selected.isAll,
            onTap: () => onSelect(const CategoryFilter.all()),
          ),
          for (final Category category in categories) ...[
            const SizedBox(width: 8),
            FmChip(
              label: '${category.icon ?? categoryIconFor(category.name)} ${category.name} (${counts[category.id] ?? 0})',
              selected: selected.categoryId == category.id,
              onTap: () => onSelect(CategoryFilter.category(category.id)),
            ),
          ],
        ],
      ),
    );
  }
}
