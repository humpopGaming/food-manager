// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `<!-- CHECKED ITEMS SHEET -->` (lines 638-664) and `<!-- LIST ITEM SIZE
// SHEET -->` (lines 666-692) blocks, and the `DELETE_OPTS`/`deleteOptions`/
// `ITEM_SIZE_OPTS`/`itemSizeOptions` row-model builders (lines 1904-1914) —
// same `rowStyle`/`labelStyle` shape, different value lists, modeled here as
// one generic component rather than two near-duplicates. Full extraction at
// `specs/008-design-system-component-library/extractions/
// PickerAndVoiceAssistance.md` §1a/§2, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - Composes `FmBottomSheet` but leaves `onDone` null and draws its own
//   title+Done header row, same precedent as `FmJoinSharedListSheet`/
//   `FmEditCategorySheet`: the shell's fixed Done-only slot has no room for
//   a title on the same row.
// - The options card uses `colors.canvas` (not `colors.surfaceCard`) and a
//   rounded `10px` radius (not `FmSettingsGroup`'s unrounded `0`) — a real,
//   confirmed difference from the Settings screen's own group cards; see
//   §1a's note. Row padding is `15px 16px`, not `FmSettingsRow`'s
//   `16px 16px` — `SettingsScreen.md` §1 already flagged this exact
//   discrepancy as belonging to this piece.
// - Selecting an option both invokes [onSelect] and closes the sheet in one
//   tap (`setDeleteTime`/`setItemSize` both set `..SheetOpen: false` in the
//   same call) — no separate confirm step.
// - The selected-row checkmark is a stroke on the row's own (non-green)
//   background, same as `FmSettingsRow`'s established precedent — checked
//   explicitly against this build-out's known "small text on a green fill"
//   bug class (see the extraction spec §9): not applicable here, plain
//   `colors.green` icon stroke, not `colors.textOnAccent`.
library;

import 'package:flutter/material.dart';

import '../overlays/bottom_sheet_shell.dart';
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

/// One selectable option in an [FmSettingsOptionPickerSheet]: a caller-owned
/// [value] (compared via `==` against the sheet's `selected`) and its
/// display [label].
@immutable
class FmPickerOption<T> {
  const FmPickerOption({required this.value, required this.label});

  final T value;
  final String label;
}

/// The shared shape behind the prototype's "Checked items" (auto-delete
/// timing) and "List item size" (row density) picker sheets — title + Done
/// header, a description line, and a rounded card of selectable option rows
/// (green checkmark on the currently-selected one). Generic over the
/// option's value type so both `AutoDeleteMinutes` and `ListItemSize`
/// (neither of which this design-system layer imports — see
/// `lib/services/settings_service.dart`) can reuse the same widget; the
/// caller supplies already-resolved [FmPickerOption] labels. See
/// `specs/008-design-system-component-library/extractions/
/// PickerAndVoiceAssistance.md` §1a for the full anatomy/behavior
/// extraction.
class FmSettingsOptionPickerSheet<T> extends StatelessWidget {
  const FmSettingsOptionPickerSheet({
    required this.title,
    required this.description,
    required this.options,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final String title;
  final String description;
  final List<FmPickerOption<T>> options;

  /// The currently-selected value — compared against each option's
  /// [FmPickerOption.value] via `==`.
  final T selected;

  /// Invoked with the tapped option's value; the sheet closes itself
  /// immediately after (see file header — selecting and closing are one
  /// gesture in the prototype).
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return FmBottomSheet(
      key: const Key('fm-settings-option-picker-sheet'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.textHi,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                GestureDetector(
                  key: const Key('fm-settings-option-picker-done'),
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Text(
                    'Done',
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.green,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              description,
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 13,
                height: 1.5,
                color: colors.textMuted,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: Container(
              key: const Key('fm-settings-option-picker-card'),
              decoration: BoxDecoration(
                color: colors.canvas,
                border: Border.all(color: colors.border),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < options.length; i++) ...<Widget>[
                    if (i > 0)
                      Container(
                        key: Key('fm-settings-option-picker-divider-$i'),
                        height: FmBorderWidth.divider,
                        color: colors.border,
                      ),
                    _OptionRow<T>(
                      option: options[i],
                      isSelected: options[i].value == selected,
                      onTap: () {
                        onSelect(options[i].value);
                        Navigator.of(context).maybePop();
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionRow<T> extends StatelessWidget {
  const _OptionRow({
    required this.option,
    required this.isSelected,
    required this.onTap,
    super.key,
  });

  final FmPickerOption<T> option;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 15,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected ? colors.textPrimary : colors.textSecondary,
                  ),
                ),
              ),
              if (isSelected) ...<Widget>[
                const SizedBox(width: 8),
                SizedBox(
                  key: const Key('fm-settings-option-picker-checkmark'),
                  width: 20,
                  height: 20,
                  child: CustomPaint(painter: _CheckmarkPainter(color: colors.green)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// `M20 6L9 17l-5-5`, 24x24 viewBox, `stroke-width:2.6` — same path as
/// `FmSettingsRow`'s checkmark glyph, duplicated per this project's
/// established "same value, different semantic source, separate token/
/// painter" convention rather than sharing a private class across files.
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
