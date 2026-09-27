// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `components/core/Chip.jsx`
// (mirrored, no `.prompt.md`) — "small outline pill used for quick-select
// unit chips (L, kg, mL, g) in the edit-item sheet". Read 2026-08-15.
//
// This is the FIRST `core/` component in the library — a generic
// selectable pill, not specific to units. Its only current caller is
// `FmEditItemSheet`'s unit-chip row (`EditItemSheet.md` §1/§8), but the
// widget itself takes a plain `label`/`selected`/`onTap`, matching
// `Chip.jsx`'s own generic contract rather than being hardcoded to units.
//
// Translation decision (see `EditItemSheet.md` §2 for the full trace): the
// live prototype's actual EDIT ITEM SHEET markup renders every unit chip
// with a single static `chipStyle`, never conditioning it on whether that
// chip's label is the currently-selected unit — confirmed by grep, no
// `isSelected`/`selectedUnit`/`editingItem.unit ===` comparison exists
// anywhere near that markup. `Chip.jsx` (the same project's own reference
// component for this exact chip) DOES define a `selected` prop with
// distinct filled/outline styling. `FmChip` is built with `Chip.jsx`'s full
// contract and wired up by its caller, since shipping mutually-exclusive
// selectable chips with zero visual feedback would be a real usability
// regression rather than a faithful port of intended behavior.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// A small outline/filled pill, selectable, per `components/core/Chip.jsx`.
class FmChip extends StatelessWidget {
  const FmChip({
    required this.label,
    required this.onTap,
    this.selected = false,
    super.key,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    // Bug #12 (2026-09-26 QA pass): measured 24-36dp tall on a real device,
    // under Android's 48dp minimum tap target. `ConstrainedBox` + `Center`
    // grows the TAPPABLE area to at least 48dp (when the surrounding row
    // gives it the room — see category_filter_chips.dart/lists_home_page.dart's
    // own height bump) without stretching the visible pill, which stays a
    // fixed `FmSpacing.chipHeight` regardless of how much room it's given.
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: FmSpacing.tapTargetMinAndroid),
        child: Center(
          child: Container(
            height: FmSpacing.chipHeight,
            padding: const EdgeInsets.symmetric(horizontal: FmSpacing.chipPadX),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              // greenFill, not green: this fill carries `textOnAccent` (black)
              // text on top and needs the lighter of the app's two greens to
              // clear WCAG AA 4.5:1 — see FmColorScheme.greenFill's doc comment.
              color: selected ? colors.greenFill : colors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(FmRadius.pill),
              // STITCH-HANDOVER.md §2.2: unselected chips use a subtle drop
              // shadow (Tailwind `shadow-sm`), not a border.
              boxShadow: selected ? null : FmShadow.card,
            ),
            child: Text(
              label,
              style: FmTypography.chipLabel.copyWith(
                // `textOnAccent`, not `checkGlyph`: this is running text at
                // 11px, which needs WCAG's 4.5:1 small-text bar rather than
                // checkGlyph's icon-tuned 3:1 — checkGlyph's light-theme value
                // (white) measured ~3.97:1 here and failed it (critic finding,
                // 2026-08-15). See `FmColorScheme.textOnAccent`'s doc comment.
                color: selected ? colors.textOnAccent : colors.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
