// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `allDone` block (`allDone: total > 0 && activeCount === 0`,
// `padding:'28px 16px 20px';text-align:center;font-size:14px;color:#707a8a`),
// read 2026-08-15. Full extraction at
// `specs/008-design-system-component-library/extractions/
// ShoppingListScreen.md` §2. See `FmShoppingEmptyState`'s header for why
// this is a distinct component, not a shared one.
library;

import 'package:flutter/widgets.dart';

import '../tokens/colors.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// Shown when the list has at least one item and every unchecked item has
/// been checked off (but the checked-items section itself may be
/// collapsed) — "Everything's grabbed." Distinct from
/// [FmShoppingEmptyState] (a list with zero items at all).
class FmAllDoneNotice extends StatelessWidget {
  const FmAllDoneNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FmSpacing.allDoneNoticePadX,
        FmSpacing.allDoneNoticePadTop,
        FmSpacing.allDoneNoticePadX,
        FmSpacing.allDoneNoticePadBottom,
      ),
      child: Center(
        child: Text(
          "Everything's grabbed.",
          style: FmTypography.allDoneNotice.copyWith(color: colors.textMuted),
        ),
      ),
    );
  }
}
