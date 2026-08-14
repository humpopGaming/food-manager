// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), read 2026-08-09.
//
// `tokens/spacing.css` only names the row-padding/gap/checkbox-size steps
// as CSS custom properties. The per-density name/qty/note/grip/checkIcon
// sizes below have no CSS var at all — they only exist as the `ITEM_SIZES`
// JS object inside `Food Manager.dc.html` itself (the higher-ranked
// source, ground truth for every value per the spec's conflict rule).
// `components/lists/ItemRow.jsx`'s own `SIZES` map is an approximation of
// this (e.g. checkIcon derived as `box - 6`) that doesn't match the real
// app's numbers — the values below are copied from `Food Manager.dc.html`,
// not the approximated component file.
library;

/// The app's single density lever (Settings > List item size). `large` is
/// the documented default.
enum FmDensity { small, medium, large }

/// Per-density measurements for `ItemRow`, from `Food Manager.dc.html`'s
/// `ITEM_SIZES` map.
class FmItemRowDensityValues {
  const FmItemRowDensityValues({
    required this.rowPadY,
    required this.gap,
    required this.checkboxSize,
    required this.checkIconSize,
    required this.gripSize,
    required this.nameSize,
    required this.qtySize,
    required this.noteSize,
  });

  final double rowPadY;
  final double gap;
  final double checkboxSize;
  final double checkIconSize;
  final double gripSize;
  final double nameSize;
  final double qtySize;
  final double noteSize;
}

class FmSpacing {
  const FmSpacing._();

  /// `${pad}px 16px ${pad}px 13px` in `ItemRow.jsx` — the horizontal
  /// padding is fixed, only vertical padding is density-driven.
  static const double rowPadXLeft = 13;
  static const double rowPadXRight = 16;

  /// `gripStyle.paddingLeft` in `Food Manager.dc.html` — extra inset
  /// before the drag grip, on top of the row's density gap.
  static const double gripLeadingInset = 2;

  static const Map<FmDensity, FmItemRowDensityValues> itemRow = {
    FmDensity.small: FmItemRowDensityValues(
      rowPadY: 8,
      gap: 10,
      checkboxSize: 18,
      checkIconSize: 11,
      gripSize: 15,
      nameSize: 14,
      qtySize: 11,
      noteSize: 12,
    ),
    FmDensity.medium: FmItemRowDensityValues(
      rowPadY: 11,
      gap: 12,
      checkboxSize: 21,
      checkIconSize: 12,
      gripSize: 16,
      nameSize: 15,
      qtySize: 11.5,
      noteSize: 12.5,
    ),
    FmDensity.large: FmItemRowDensityValues(
      rowPadY: 15,
      gap: 14,
      checkboxSize: 24,
      checkIconSize: 14,
      gripSize: 18,
      nameSize: 16,
      qtySize: 12,
      noteSize: 13,
    ),
  };

  /// Android translation (spec Edge Cases): the app's own web touch target
  /// is a 10px padding + negative margin trick around the checkbox
  /// (effectively box+20px — still under 48dp at every density). Android's
  /// accessibility minimum is 48dp regardless, so the checkbox keeps its
  /// visual size but gains a hit area of at least this value instead.
  static const double tapTargetMinAndroid = 48;

  /// `group.headerStyle` padding (`'13px 16px 11px'`) — no `.prompt.md`
  /// backs this element (see `category_header.dart`'s header comment).
  static const double categoryHeaderPadTop = 13;
  static const double categoryHeaderPadX = 16;
  static const double categoryHeaderPadBottom = 11;
}
