// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s Lists
// Home `noLists` block (lines ~181-186), read 2026-08-15. Full extraction
// at `specs/008-design-system-component-library/extractions/
// ListsHome.md`.
//
// No `components/` entry backs this element — derived directly from the
// prototype, same as `FmListRow`/`FmAddListBar`. Please confirm this
// matches intent before it's treated as settled.
//
// Translation decision: `lib/pages/lists_home_page.dart`'s pre-existing
// empty state ("No lists yet." with a green-underlined trailing period,
// "Add one below to get started.", 36px) does not match the prototype's
// actual Lists Home empty-state copy/sizing at all — that styling
// (green-underlined period, oversized title) belongs to a *different*
// screen's empty state (the shopping-list screen's "Nothing to grab.",
// a separate `sc-if` block entirely). This widget implements the real
// Lists Home copy/sizing instead ("No lists yet" / "Add your first
// shopping list below.", 26px, no decoration) — flagged in the extraction
// spec in case the larger/decorated version was an intentional
// divergence rather than a copy-paste mistake.
library;

import 'package:flutter/widgets.dart';

import '../tokens/colors.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// Shown on Lists Home when there are zero lists. The add-list bar stays
/// visible above/below this (per the prototype, it's not gated on
/// `hasLists`) so a first list can always be added — that's the caller's
/// responsibility to compose, not this widget's.
class FmListsHomeEmptyState extends StatelessWidget {
  const FmListsHomeEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FmSpacing.listsHomeEmptyPadX,
        FmSpacing.listsHomeEmptyPadTop,
        FmSpacing.listsHomeEmptyPadX,
        FmSpacing.listsHomeEmptyPadBottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            'No lists yet',
            textAlign: TextAlign.center,
            style: FmTypography.listsHomeEmptyTitle.copyWith(
              color: colors.textHi,
            ),
          ),
          const SizedBox(height: FmSpacing.listsHomeEmptyGap),
          Text(
            'Add your first shopping list below.',
            textAlign: TextAlign.center,
            style: FmTypography.listsHomeEmptySubtitle.copyWith(
              color: colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
