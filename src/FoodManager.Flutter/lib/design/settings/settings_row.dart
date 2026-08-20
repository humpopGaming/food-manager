// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `components/settings/
// SettingsRow.jsx`/`.prompt.md` (mirrored) cross-checked against
// `Food Manager.dc.html`'s Settings screen block (`showSettings`, lines
// ~77-118: About/Version, Shared lists/Accept shared list, Checked
// items/Delete after, List item size/Row size) and its `itemSizeOptions`
// row-model builder (lines ~1911-1913, the picker-sheet's own selected/
// unselected row styling). Read 2026-08-15. Full extraction at
// `specs/008-design-system-component-library/extractions/
// SettingsScreen.md`.
//
// Translation decisions (full trace in the extraction spec):
// - `SettingsRow.jsx`'s contract only covers two trailing shapes (a mono
//   `value` OR a `selected` checkmark). The prototype's actual Settings
//   screen needs a THIRD shape the `.jsx` file doesn't show: a muted
//   trailing label plus a right chevron, for rows that navigate to a
//   separate sheet ("Accept shared list", "Delete after", "Row size").
//   Added as [trailingText]/[chevron] rather than inventing a new
//   component, since it's the same row anatomy (label left, trailing
//   right, tap target, danger/selected states) with one more trailing
//   variant — ground truth (the prototype) wins over the reference
//   component's narrower contract, per spec.md's conflict rule.
// - The selected-row checkmark (`stroke="var(--fm-green)"`) is drawn on the
//   row's own normal (non-green) background — it is never a glyph sitting
//   on top of a `colors.green` FILL. So this is plain icon-stroke content,
//   not the "small text/glyph on a green fill" scenario that needs
//   `colors.textOnAccent` (see `FmColorScheme.textOnAccent`'s doc comment
//   and the `FmChip` selected-state precedent it fixed) — `colors.green`
//   itself is used directly as the icon's stroke color, same as
//   `FmCategoryRow`'s green left-border accent. Checked explicitly per this
//   piece's brief; recorded here rather than silently assumed. If a future
//   picker ever renders a green-FILLED selected pill/row (unlike anything
//   in this screen), that would need `textOnAccent` for its label text —
//   not applicable to `FmSettingsRow` today.
// - `value`'s mono/yellow styling (`components/settings/SettingsRow.jsx`)
//   is reserved for genuinely value-like read-only data (the app version
//   number) — free-text read-only info (e.g. a signed-in email address)
//   uses [trailingText] instead, so a long email doesn't get mis-rendered
//   in the numeric/tabular mono style meant for version strings.
// - Every text node (`label`, [value], [trailingText]) is wrapped in
//   `Expanded`/`Flexible` with `maxLines: 1`/`TextOverflow.ellipsis` — this
//   project's recurring "missing Expanded on a Row's text child" overflow
//   bug class (see `FmItemRow`/`FmCategoryRow` precedent) is checked
//   explicitly here, with a 360-412dp long-value regression test in
//   `test/design/settings/settings_row_test.dart`.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// Row primitive for the Settings screen (and future context-menu-style
/// lists), per `components/settings/SettingsRow.jsx`. One of three trailing
/// shapes, chosen by which optional parameter is set (checked in this
/// order): [selected] → green checkmark; [value] → mono/tabular yellow
/// read-only value; otherwise [chevron]/[trailingText] → an optional muted
/// label plus an optional right chevron (used together for navigational
/// rows that show a current selection and open a picker, or alone for a
/// plain "Signed in as ..." info row / a chevron-only navigational row).
/// See `specs/008-design-system-component-library/extractions/
/// SettingsScreen.md` for the full anatomy/behavior extraction.
class FmSettingsRow extends StatelessWidget {
  const FmSettingsRow({
    required this.label,
    this.value,
    this.selected = false,
    this.danger = false,
    this.chevron = false,
    this.trailingText,
    this.onTap,
    super.key,
  });

  /// The row's primary label. Always shown, always given `Expanded` +
  /// single-line ellipsis (see file header — the overflow bug-class check).
  final String label;

  /// Read-only mono/tabular value (e.g. the app version). Mutually
  /// exclusive with [selected] in practice — [selected] takes precedence if
  /// both are somehow set.
  final String? value;

  /// True for the currently-selected option in a picker-style list of
  /// rows — shows a green checkmark instead of [value]/[chevron].
  final bool selected;

  /// Danger styling (destructive action) — red label. Not used by any row
  /// on the Settings screen itself today (`Food Manager.dc.html`'s Settings
  /// screen has no destructive row — "Delete list" lives on the separate
  /// list-actions sheet), but part of `SettingsRow.jsx`'s documented
  /// contract, so supported here for any future caller.
  final bool danger;

  /// Shows a right chevron, for rows that navigate to a separate
  /// sheet/page. Combine with [trailingText] to also show the row's current
  /// value inline (e.g. "Delete after" → "10 minutes ›").
  final bool chevron;

  /// Muted trailing text, shown before the chevron if [chevron] is also
  /// true, or alone (no chevron) for a plain read-only info row (e.g.
  /// "Signed in as" → an email address).
  final String? trailingText;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;

    final Widget labelWidget = Expanded(
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: FmTypography.settingsRowLabel.copyWith(
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: danger ? colors.red : colors.textPrimary,
        ),
      ),
    );

    Widget? trailingWidget;
    if (selected) {
      trailingWidget = SizedBox(
        key: const Key('fm-settings-row-checkmark'),
        width: FmSpacing.settingsCheckmarkSize,
        height: FmSpacing.settingsCheckmarkSize,
        child: CustomPaint(painter: _CheckmarkPainter(color: colors.green)),
      );
    } else if (value != null) {
      trailingWidget = Flexible(
        child: Text(
          value!,
          key: const Key('fm-settings-row-value'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: FmTypography.settingsRowValue.copyWith(color: colors.yellow),
        ),
      );
    } else if (chevron || trailingText != null) {
      trailingWidget = Flexible(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (trailingText != null) ...<Widget>[
              Flexible(
                child: Text(
                  trailingText!,
                  key: const Key('fm-settings-row-trailing-text'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: FmTypography.settingsRowTrailingText
                      .copyWith(color: colors.textMuted),
                ),
              ),
              if (chevron) const SizedBox(width: FmSpacing.settingsRowTrailingGap),
            ],
            if (chevron)
              SizedBox(
                key: const Key('fm-settings-row-chevron'),
                width: FmSpacing.settingsChevronSize,
                height: FmSpacing.settingsChevronSize,
                child: CustomPaint(painter: _ChevronPainter(color: colors.textMuted)),
              ),
          ],
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(FmSpacing.settingsRowPad),
          child: Row(
            children: <Widget>[
              labelWidget,
              if (trailingWidget != null) ...<Widget>[
                const SizedBox(width: FmSpacing.settingsRowTrailingGap),
                trailingWidget,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// `M20 6L9 17l-5-5`, 24x24 viewBox, `stroke-width:2.6` — same path as
/// `FmItemRow`'s checked-checkbox glyph, but stroked directly (never
/// painted on a green fill here, see file header).
class _CheckmarkPainter extends CustomPainter {
  const _CheckmarkPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Path path = Path()
      ..moveTo(size.width * (20 / 24), size.height * (6 / 24))
      ..lineTo(size.width * (9 / 24), size.height * (17 / 24))
      ..lineTo(size.width * (5 / 24), size.height * (12 / 24));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CheckmarkPainter oldDelegate) => oldDelegate.color != color;
}

/// `M9 18l6-6-6-6`, 24x24 viewBox, `stroke-width:1.8`.
class _ChevronPainter extends CustomPainter {
  const _ChevronPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Path path = Path()
      ..moveTo(size.width * (9 / 24), size.height * (18 / 24))
      ..lineTo(size.width * (15 / 24), size.height * (12 / 24))
      ..lineTo(size.width * (9 / 24), size.height * (6 / 24));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) => oldDelegate.color != color;
}
