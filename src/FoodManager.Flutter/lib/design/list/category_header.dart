// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `groups[].headerStyle` + its `<span>{{ group.label }}</span>`, read
// 2026-08-09.
//
// Flagged per the spec's Design Source of Truth section: "when a needed
// element has no `components/` entry, derive its spec from the prototype
// + screenshots, record it as a translation decision, and flag it for the
// owner to confirm — do not silently invent it." No `CategoryHeader.
// prompt.md`/`.jsx` exists in this project — `components/lists/
// CategoryRow.jsx` is a different element (the reorderable row on the
// *Categories management* screen, with a locked badge and its own drag
// grip). This widget is the shopping-list screen's sticky divider above
// each category's items, derived directly from the prototype's inline
// `headerStyle`/label styles since no standalone component file covers it.
// Please confirm this matches intent before it's treated as settled.
//
// Translation decisions:
// - `position: sticky` has no port here — this renders as a plain
//   in-flow header. True sticky-while-scrolling behavior needs
//   `CustomScrollView`/`SliverPersistentHeader` plumbing that belongs to
//   the list *page*, not this row-level widget; deferred to P3.
// - `text-transform: uppercase` has no `TextStyle` equivalent — the label
//   is uppercased in Dart instead.
//
// 2026-08-15 addition (`ShoppingListScreen.md`): the prototype's
// `group.headerStyle` block also renders `{{ group.count }}` — the
// category's active (unchecked) item count, right-aligned, mono/tabular,
// `14px`/`w600`/`colors.yellow` (`font:600 14px 'JetBrains Mono',monospace;
// color:#FCD535` in the source). Neither this widget nor the pre-migration
// page rendered it before. Added as an optional [count] (omitted entirely
// when null, so every existing call site is unaffected) since "header
// with count" is explicitly in this piece's scope.
library;

import 'package:flutter/widgets.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// The shopping-list screen's category divider: an uppercase label (plus
/// an optional active-item [count]) over a 3px green bottom rule, shown
/// above each category's item group.
///
/// App redesign (Stitch, spec 014): Stitch's category headers carry a
/// leading emoji per category (🥬 Produce, 🧀 Dairy, 🫙 Pantry, ...).
/// [icon] is an optional leading glyph — callers resolve it (see
/// `categoryIconFor` in this file) rather than this widget owning any
/// category-name knowledge. There is no persisted, user-chosen icon on
/// `Category` yet; that belongs to the (not-yet-redesigned) Customize
/// Category Sheet screen, which Stitch's own AI-chat history shows the
/// user already planning ("a design that shows 100 icons the user can
/// choose"). This is a display-only, name-keyword-derived fallback so the
/// Shopping List screen isn't blocked on that future screen's work.
class FmCategoryHeader extends StatelessWidget {
  const FmCategoryHeader({required this.label, this.count, this.icon, super.key});

  final String label;

  /// Active (unchecked) item count for this category. Omitted when null.
  final int? count;

  /// Leading emoji/glyph, e.g. from [categoryIconFor]. Omitted when null.
  final String? icon;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    // STITCH-HANDOVER.md §2.3: real Stitch markup has no bottom rule at all
    // (the earlier green underline here was a round-2 invention), the label
    // is title case (not uppercased), the emoji sits in its own small
    // rounded-square badge, and the count is a "N items" pill, not a bare
    // number.
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FmSpacing.categoryHeaderPadX,
        FmSpacing.categoryHeaderPadTop,
        FmSpacing.categoryHeaderPadX,
        FmSpacing.categoryHeaderPadBottom,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.secondaryContainer.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(icon!, style: const TextStyle(fontSize: 13)),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    style: FmTypography.categoryHeader.copyWith(color: colors.onSurface),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(FmRadius.pill),
              ),
              child: Text(
                '$count items',
                style: FmTypography.categoryHeaderCount
                    .copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Name-keyword → emoji fallback for [FmCategoryHeader.icon] and
/// `FmCategoryFilterChips`, until a real per-category icon exists (see this
/// file's header comment). Matches on substrings so e.g. "Fresh Produce &
/// Herbs" and "Produce" both resolve; first match wins; unmatched
/// categories fall back to a generic cart glyph rather than nothing, so
/// every header/chip has a consistent leading icon.
String categoryIconFor(String categoryName) {
  final String n = categoryName.toLowerCase();
  const List<(String, String)> rules = [
    ('produce', '🥬'),
    ('fruit', '🥬'),
    ('veg', '🥬'),
    ('dairy', '🧀'),
    ('bakery', '🧀'),
    ('deli', '🧀'),
    ('pantry', '🫙'),
    ('essential', '🫙'),
    ('meat', '🥩'),
    ('seafood', '🐟'),
    ('fish', '🐟'),
    ('frozen', '🧊'),
    ('beverage', '🥤'),
    ('drink', '🥤'),
    ('snack', '🍿'),
    ('household', '🧽'),
    ('cleaning', '🧽'),
    ('baby', '🍼'),
    ('pet', '🐾'),
    ('health', '💊'),
    ('beauty', '💄'),
  ];
  for (final (String keyword, String icon) in rules) {
    if (n.contains(keyword)) {
      return icon;
    }
  }
  return '🛒';
}
