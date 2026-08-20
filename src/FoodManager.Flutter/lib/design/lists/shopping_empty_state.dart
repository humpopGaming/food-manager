// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `isEmpty` block (`total === 0`), read 2026-08-15. Full extraction at
// `specs/008-design-system-component-library/extractions/
// ShoppingListScreen.md` §2.
//
// Confirmed DISTINCT from `FmAllDoneNotice` (`allDone` block below) — two
// separate `sc-if`s in the prototype with different copy, sizes, and
// trigger conditions: `isEmpty` fires when the list has zero items at all
// ("Nothing to grab.", 40px hero), `allDone` fires when the list has items
// but every one is checked ("Everything's grabbed.", 14px inline notice).
// Not the same state re-skinned — don't merge them.
//
// Translation decision / flagged gap: the prototype renders a small
// absolutely-positioned green underline mark beneath the title's final
// period (`position:absolute;left:0;right:-2px;bottom:2px;height:4px`),
// sized to that character's own rendered width. Flutter's `RichText`
// doesn't expose per-glyph metrics without a manual `TextPainter`
// measurement pass, so this is ported as the pre-migration page's own
// simplification did: the period rendered in solid green instead of
// getting a separate underline stripe. Flagged rather than guessed at a
// fixed pixel width for the stripe.
library;

import 'package:flutter/widgets.dart';

import '../tokens/colors.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// The shopping-list screen's true-empty state: no items on the list at
/// all. Distinct from [FmAllDoneNotice] — see this file's header.
class FmShoppingEmptyState extends StatelessWidget {
  const FmShoppingEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          FmSpacing.shoppingEmptyPadX,
          0,
          FmSpacing.shoppingEmptyPadX,
          FmSpacing.shoppingEmptyPadBottom,
        ),
        child: Text.rich(
          textAlign: TextAlign.center,
          TextSpan(
            style: FmTypography.shoppingEmptyTitle.copyWith(color: colors.textHi),
            children: [
              const TextSpan(text: 'Nothing to grab'),
              TextSpan(text: '.', style: TextStyle(color: colors.green)),
            ],
          ),
        ),
      ),
    );
  }
}
