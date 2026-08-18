// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `<!-- PROGRESS -->` block (`height:3px;background:#1e2329`) and
// `progressStyle` (`height:'100%', width:'${pct}%', background:'#1FD07A',
// transition:'width .25s ease'`), read 2026-08-15. Full extraction at
// `specs/008-design-system-component-library/extractions/
// ShoppingListScreen.md` §1.
//
// No `components/` entry backs this element — derived directly from the
// prototype, same convention as `FmAddListBar`/`FmListRow`. Please confirm
// this matches intent before it's treated as settled.
//
// Translation decisions:
// - The pre-migration page (`lib/pages/shopping_list_page.dart`) already
//   had an inline equivalent, but animated the fill over 350ms with
//   `Curves.easeOut` — this widget corrects that to the prototype's actual
//   250ms/`ease` (`FmMotion.progressBar`/`progressBarCurve`).
// - Track color is `colors.surfaceCard` (`#1e2329`), NOT `colors.border`
//   (`#2b3139`) — the pre-migration page used `AppColors.borderStrong`
//   here, which resolved to the wrong hex; corrected to match the
//   prototype's literal `background:#1e2329`.
library;

import 'package:flutter/widgets.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';

/// The shopping-list screen's progress bar: a thin track with an
/// animated fill proportional to [progress] (checked / total items).
class FmShoppingProgressBar extends StatelessWidget {
  const FmShoppingProgressBar({required this.progress, super.key});

  /// Fraction of items checked, `0.0`–`1.0`. Values outside that range are
  /// clamped.
  final double progress;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return SizedBox(
      height: FmSpacing.progressBarHeight,
      child: Stack(
        children: [
          ColoredBox(color: colors.surfaceCard),
          AnimatedFractionallySizedBox(
            duration: FmMotion.progressBar,
            curve: FmMotion.progressBarCurve,
            widthFactor: progress.clamp(0, 1),
            child: ColoredBox(color: colors.green),
          ),
        ],
      ),
    );
  }
}
