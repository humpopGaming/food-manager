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
class FmCategoryHeader extends StatelessWidget {
  const FmCategoryHeader({required this.label, this.count, super.key});

  final String label;

  /// Active (unchecked) item count for this category. Omitted when null.
  final int? count;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border(
          bottom: BorderSide(
            color: colors.green,
            width: FmBorderWidth.active,
          ),
        ),
      ),
      child: Padding(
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
              child: Text(
                label.toUpperCase(),
                style: FmTypography.categoryHeader.copyWith(color: colors.textHi),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 8),
              Text(
                '$count',
                style: FmTypography.categoryHeaderCount
                    .copyWith(color: colors.yellow),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
