// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// "ADD BAR" block (lines ~330-353) and its `onInput`/`onQtyInput`/
// `onQtyInc`/`onQtyDec`/`addItem` handlers (`newItem`/`newItemQty` state,
// default `newItemQty: '1'`), read 2026-08-15. Full extraction at
// `specs/008-design-system-component-library/extractions/
// ShoppingListScreen.md` §4.
//
// Translation decisions:
// - **Quantity stepper, no unit chips**: the prototype's add bar has a
//   name field, a quantity field with mini +/- stepper buttons, and the
//   submit button — confirmed by reading the literal markup. Unit chips
//   (`unitChips: ['L','kg','mL','g']`) exist ONLY on the separate
//   `EditItemSheet` (`lib/widgets/edit_item_sheet.dart`, opened by
//   double-tapping a row, out of this component's scope, not part of the
//   design system library yet) — never on the add bar. The task inventory
//   for this piece said "add-item bar with quantity steppers and unit
//   chips"; the "unit chips" half doesn't match the prototype, so it is
//   NOT built here — flagged rather than invented. `FmChip` (from
//   `components/core/Chip.jsx`) is not needed by this component as a
//   result.
// - The quantity field is a genuinely NEW capability for
//   `lib/pages/shopping_list_page.dart` (the pre-migration add flow never
//   captured a quantity at add time — only via the post-hoc edit sheet).
//   This is a deliberate, ground-truth-backed functional addition, not
//   just a re-skin: the prototype's `addItem()` always submits
//   `newItemQty` (default `'1'`) alongside the name. `ShoppingItem.
//   quantity`/the repository's `add()` already support this field —
//   nothing in `lib/services` changes, only the page now populates it.
//   Flagged prominently since it's the one part of this piece that isn't
//   pure presentation.
// - Submit-button shape: `addBtnStyle`'s `borderRadius:'10px'` — the
//   pre-migration page used a fully round pill
//   (`BorderRadius.circular(9999)`), corrected here to match.
//
// App redesign (Stitch, spec 014 round 2, T-SL-15): restyled to Stitch's
// rounded-pill look — no prototype/DESIGN.md source (DESIGN.md's own
// "Shapes" section explicitly unifies the add-item field and submit button
// at one `md` (12px) radius, "corrects the old pill-shaped submit button" —
// the *opposite* of this task's literal ask; this Stitch-sourced track
// overrides that, same precedent as `list_row.dart`'s `cardStyle`). The
// name/qty fields use a large-but-not-fully-round 20px radius rather than a
// true stadium/pill (radius = height/2 = 26) — a true pill would curve the
// box's own top-left corner enough to clip the floating "Name"/"Quantity"
// label sitting at `left:12,top:8`, well inside a 26px corner radius. The
// submit button (a plain centered glyph, no label to clip) is a true
// circle instead.

// - The quantity field's `opacity: s.newItem.trim() ? 1 : 0.5` (enabled
//   only once a name is typed) is ported as `enabled` on both the field
//   and its stepper buttons, with 0.5 opacity applied via `Opacity`
//   wrapping the whole quantity field.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// The shopping-list screen's add-item bar: a name field, a quantity
/// stepper field (enabled once a name is typed), and a submit button.
class FmAddItemBar extends StatefulWidget {
  const FmAddItemBar({required this.onSubmit, super.key});

  /// Invoked with the trimmed item name and the current quantity
  /// (`newItemQty`, default `1`, floored at `0`). Never invoked for an
  /// empty/whitespace-only name.
  final void Function(String name, int quantity) onSubmit;

  @override
  State<FmAddItemBar> createState() => _FmAddItemBarState();
}

/// See this file's header: pronounced rounding without a true stadium/pill
/// (which would clip the fields' floating labels).
const double _fieldRadius = 20;

class _FmAddItemBarState extends State<FmAddItemBar> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _qtyController = TextEditingController(text: '1');

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_onChanged);
  }

  @override
  void dispose() {
    _nameController.removeListener(_onChanged);
    _nameController.dispose();
    _qtyController.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  bool get _canSubmit => _nameController.text.trim().isNotEmpty;

  /// Whole numbers only, floored at 1 (spec 015 US3 — a shopping-list item
  /// is inherently "at least one"; never 0). Invalid/empty/decimal manual
  /// entry (e.g. a bare `int.tryParse` failure, or a decimal that parses as
  /// 0 via `int.tryParse`) also falls back to 1, not 0.
  int get _qty {
    final int? parsed = int.tryParse(_qtyController.text);
    if (parsed == null || parsed < 1) {
      return 1;
    }
    return parsed;
  }

  bool get _canDecrement => _qty > 1;

  void _adjustQty(int delta) {
    setState(() => _qtyController.text = (_qty + delta).clamp(1, 1 << 30).toString());
  }

  void _submit() {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      return;
    }
    final int quantity = _qty;
    _nameController.clear();
    _qtyController.text = '1';
    widget.onSubmit(name, quantity);
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final bool canSubmit = _canSubmit;

    return ColoredBox(
      color: colors.canvas,
      child: Container(
        height: FmSpacing.addItemBarHeight,
        padding: const EdgeInsets.fromLTRB(
          FmSpacing.addItemBarPadX,
          FmSpacing.addItemBarPadTop,
          FmSpacing.addItemBarPadX,
          FmSpacing.addItemBarPadTop,
        ),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: colors.border, width: FmBorderWidth.divider),
          ),
        ),
        child: Row(
          spacing: FmSpacing.addBarGap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _nameField(colors)),
            _qtyField(colors, canSubmit),
            _submitButton(colors, canSubmit),
          ],
        ),
      ),
    );
  }

  Widget _nameField(FmColorScheme colors) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.border,
        borderRadius: BorderRadius.circular(_fieldRadius),
      ),
      child: Stack(
        children: [
          Positioned(
            top: FmSpacing.addBarLabelTop,
            left: FmSpacing.addBarLabelLeft,
            child: IgnorePointer(
              child: Text(
                'Name',
                style: FmTypography.addBarLabel.copyWith(color: colors.textMuted),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              FmSpacing.addBarInputPadX,
              FmSpacing.addBarInputPadTop,
              FmSpacing.addBarInputPadX,
              FmSpacing.addBarInputPadBottom,
            ),
            child: TextField(
              key: const Key('fm-add-item-bar-name'),
              controller: _nameController,
              onSubmitted: (_) => _submit(),
              textInputAction: TextInputAction.next,
              style: FmTypography.addBarInput.copyWith(color: colors.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Add an item',
                hintStyle: FmTypography.addBarInput.copyWith(color: colors.textFaint),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _qtyField(FmColorScheme colors, bool enabled) {
    return AnimatedOpacity(
      key: const Key('fm-add-item-bar-qty-field-opacity'),
      opacity: enabled ? 1 : 0.5,
      duration: FmMotion.addButtonBg,
      curve: FmMotion.addButtonBgCurve,
      child: SizedBox(
        width: FmSpacing.addItemBarQtyFieldWidth,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.border,
            borderRadius: BorderRadius.circular(_fieldRadius),
          ),
          child: Stack(
            children: [
              Positioned(
                top: FmSpacing.addBarLabelTop,
                left: FmSpacing.addBarLabelLeft,
                child: IgnorePointer(
                  child: Text(
                    'Quantity',
                    style: FmTypography.addBarLabel.copyWith(color: colors.textMuted),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  FmSpacing.addBarInputPadX,
                  FmSpacing.addBarInputPadTop,
                  FmSpacing.addItemBarQtyStepColWidth,
                  FmSpacing.addBarInputPadBottom,
                ),
                child: TextField(
                  key: const Key('fm-add-item-bar-qty'),
                  controller: _qtyController,
                  enabled: enabled,
                  onSubmitted: (_) => _submit(),
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  style: FmTypography.addBarQtyInput.copyWith(color: colors.textPrimary),
                  decoration: const InputDecoration(
                    isDense: true,
                    isCollapsed: true,
                    border: InputBorder.none,
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                bottom: 0,
                width: FmSpacing.addItemBarQtyStepColWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(left: BorderSide(color: colors.canvas)),
                  ),
                  child: Column(
                    children: [
                      _miniStepButton(
                        colors,
                        key: const Key('fm-add-item-bar-qty-inc'),
                        enabled: enabled,
                        up: true,
                        onTap: () => _adjustQty(1),
                      ),
                      _miniStepButton(
                        colors,
                        key: const Key('fm-add-item-bar-qty-dec'),
                        enabled: enabled && _canDecrement,
                        up: false,
                        onTap: () => _adjustQty(-1),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniStepButton(
    FmColorScheme colors, {
    required Key key,
    required bool enabled,
    required bool up,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        key: key,
        onTap: enabled ? onTap : null,
        behavior: HitTestBehavior.opaque,
        child: Center(
          child: CustomPaint(
            size: const Size(10, 10),
            painter: _ChevronCaretPainter(
              color: enabled ? colors.textSecondary : colors.textDisabled,
              up: up,
            ),
          ),
        ),
      ),
    );
  }

  Widget _submitButton(FmColorScheme colors, bool canSubmit) {
    return GestureDetector(
      key: const Key('fm-add-item-bar-submit'),
      onTap: canSubmit ? _submit : null,
      child: AnimatedContainer(
        duration: FmMotion.addButtonBg,
        curve: FmMotion.addButtonBgCurve,
        width: FmSpacing.addBarFieldHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: canSubmit ? colors.green : colors.border,
          borderRadius: BorderRadius.circular(FmRadius.pill),
        ),
        child: CustomPaint(
          size: const Size(24, 24),
          painter: _PlusPainter(color: canSubmit ? colors.canvas : colors.textMuted),
        ),
      ),
    );
  }
}

/// `M12 5v14` + `M5 12h14`, 24x24 viewBox, `stroke-width:2.6`.
class _PlusPainter extends CustomPainter {
  const _PlusPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6 * size.width / 24
      ..strokeCap = StrokeCap.round;
    double x(double v) => size.width * (v / 24);
    double y(double v) => size.height * (v / 24);
    canvas
      ..drawLine(Offset(x(12), y(5)), Offset(x(12), y(19)), paint)
      ..drawLine(Offset(x(5), y(12)), Offset(x(19), y(12)), paint);
  }

  @override
  bool shouldRepaint(_PlusPainter oldDelegate) => oldDelegate.color != color;
}

/// Mini stepper caret, `M18 15l-6-6-6 6` (up) / `M6 9l6 6 6-6` (down),
/// 24x24 viewBox, `stroke-width:2.4`.
class _ChevronCaretPainter extends CustomPainter {
  const _ChevronCaretPainter({required this.color, required this.up});

  final Color color;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    double x(double v) => size.width * (v / 24);
    double y(double v) => size.height * (v / 24);
    final Path path = up
        ? (Path()
          ..moveTo(x(18), y(15))
          ..lineTo(x(12), y(9))
          ..lineTo(x(6), y(15)))
        : (Path()
          ..moveTo(x(6), y(9))
          ..lineTo(x(12), y(15))
          ..lineTo(x(18), y(9)));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ChevronCaretPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.up != up;
}
