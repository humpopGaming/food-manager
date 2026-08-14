// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), tokens/spacing.css (radii) and
// `Food Manager.dc.html`'s inline styles (border/stroke widths, which
// aren't named CSS custom properties in this project), read 2026-08-09.
//
// Only the values `ItemRow` actually uses are ported here (YAGNI per the
// project constitution) — e.g. `--fm-radius-sheet`/`--fm-radius-pill` are
// real tokens but unused until a component that needs them is built.
library;

import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

class FmRadius {
  const FmRadius._();

  /// Rows/blocks — `--fm-radius-none`.
  static const double none = 0;
}

class FmBorderWidth {
  const FmBorderWidth._();

  /// Row-to-row divider (`1px solid var(--fm-border-subtle)`).
  static const double divider = 1;

  /// Left accent border on the row (`3px solid ...`), also the category
  /// header's bottom rule.
  static const double active = 3;

  /// Checkbox outline, both idle and checked (`2px solid ...`).
  static const double checkbox = 2;

  /// Checkmark glyph stroke, defined in the source SVG's 24x24 viewBox
  /// (`stroke-width="3.2"`) — scale by the rendered icon size / 24 when
  /// painting at a smaller size.
  static const double checkGlyphStrokeAt24 = 3.2;
}

/// Drag-to-reorder visuals, from `Food Manager.dc.html`'s `enrich()`
/// lifted-row `fgStyle` and sibling-displacement `fgStyle`.
class FmMotion {
  const FmMotion._();

  /// `transition: transform .2s cubic-bezier(.2,.8,.2,1)` — applied to
  /// rows displaced out of the way while a sibling is being dragged.
  static const Duration displace = Duration(milliseconds: 200);
  static const Curve displaceCurve = Cubic(0.2, 0.8, 0.2, 1);
}

class FmShadow {
  const FmShadow._();

  /// `boxShadow: '0 22px 46px rgba(0,0,0,.72)'` on the lifted (mid-drag)
  /// row.
  static const List<BoxShadow> rowLifted = [
    BoxShadow(color: Color(0xB8000000), blurRadius: 46, offset: Offset(0, 22)),
  ];
}
