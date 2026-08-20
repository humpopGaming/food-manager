// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `toggleShowChecked` row (`gap:8px;padding:16px;background:#0d1013;
// border-top/bottom:1px solid #1a1f24`, `checkedVerb: showChecked ?
// 'Hide' : 'Show'`, `chevronStyle: transition:'transform .2s ease'`) and
// the auto-delete notice directly below it (`padding:'10px 16px 12px';
// font-size:12px;color:#5a6270;border-bottom:1px solid #1a1f24`), read
// 2026-08-15. Full extraction at
// `specs/008-design-system-component-library/extractions/
// ShoppingListScreen.md` §3.
//
// Translation decisions:
// - The chevron is a down/up arrow rotated 180deg when expanded (the
//   prototype's own SVG path, `M6 9l6 6 6-6`), not a separate up-arrow
//   glyph — matches `chevronStyle`'s `rotate(180deg)` toggle exactly.
// - "All checked items are auto deleted" is a static string in the
//   prototype (no interpolated duration) — the actual delete-after
//   duration lives in Settings (`AutoDeleteMinutes`, surfaced via the
//   prototype's separate "Checked items" settings sheet, `openCheckedSheet`
//   / `selectedDeleteLabel`), out of this component's scope. `FmAutoDeleteNotice`
//   renders the prototype's exact static copy; the page may still show the
//   configured duration elsewhere (Settings), untouched by this piece.
library;

import 'package:flutter/widgets.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// The shopping-list screen's collapsible checked-items section header:
/// "(N) Show/Hide checked items" with a rotating chevron. Tapping toggles
/// [expanded] via [onTap] — the caller owns the actual expand/collapse
/// state.
class FmCheckedSectionHeader extends StatelessWidget {
  const FmCheckedSectionHeader({
    required this.count,
    required this.expanded,
    required this.onTap,
    super.key,
  });

  final int count;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.canvasAlt,
          border: Border(
            top: BorderSide(color: colors.borderSubtle, width: FmBorderWidth.divider),
            bottom: BorderSide(color: colors.borderSubtle, width: FmBorderWidth.divider),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(FmSpacing.checkedSectionPad),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  '($count) ${expanded ? 'Hide' : 'Show'} checked items',
                  style: FmTypography.checkedSectionLabel
                      .copyWith(color: colors.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: FmSpacing.checkedSectionGap),
              AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: FmMotion.checkedChevron,
                curve: FmMotion.checkedChevronCurve,
                child: CustomPaint(
                  size: const Size(18, 18),
                  painter: _ChevronPainter(color: colors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "All checked items are auto deleted" — shown directly under
/// [FmCheckedSectionHeader] when expanded, above the checked item rows.
class FmAutoDeleteNotice extends StatelessWidget {
  const FmAutoDeleteNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colors.borderSubtle, width: FmBorderWidth.divider),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          FmSpacing.checkedNoticePadX,
          FmSpacing.checkedNoticePadTop,
          FmSpacing.checkedNoticePadX,
          FmSpacing.checkedNoticePadBottom,
        ),
        child: Text(
          'All checked items are auto deleted',
          style: FmTypography.checkedNotice.copyWith(color: colors.textFaint),
        ),
      ),
    );
  }
}

/// `M6 9l6 6 6-6`, 24x24 viewBox, `stroke-width:2`.
class _ChevronPainter extends CustomPainter {
  const _ChevronPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    double x(double v) => size.width * (v / 24);
    double y(double v) => size.height * (v / 24);
    final Path path = Path()
      ..moveTo(x(6), y(9))
      ..lineTo(x(12), y(15))
      ..lineTo(x(18), y(9));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ChevronPainter oldDelegate) =>
      oldDelegate.color != color;
}
