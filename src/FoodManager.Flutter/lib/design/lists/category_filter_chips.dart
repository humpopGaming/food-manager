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
    // A horizontal `ListView` gives every child a TIGHT cross-axis
    // (height) constraint equal to its own extent minus this padding's
    // vertical inset — so `FmChip`'s own `height: FmSpacing.chipHeight`
    // (24) request gets silently overridden to whatever that works out
    // to. The old `height: 40` here, minus this `vertical: 4` padding's
    // 8px total, forced every chip to 32px tall — 8px more than the 24px
    // `FmChip` actually asks for, rendering as visibly thick padding
    // above/below the label (found 2026-09-17 design QA, matches Stitch's
    // own tight `py-1.5` pill). 32 (= 24 + 4 + 4) makes the forced cross
    // axis land exactly on `FmChip`'s intended 24px instead.
    return SizedBox(
      height: 32,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
