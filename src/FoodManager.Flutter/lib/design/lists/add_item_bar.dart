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
// STITCH-HANDOVER.md §2.5 (2026-09-15): T-SL-15's pill-bar restyle above was
// itself built from a screenshot, not Stitch's real generated markup, and
// doesn't match it — the real "Floating Add Item Dock" is a different
// pattern entirely: a `rounded-2xl` card that hovers above the bottom nav
// (not a bar flush with the screen edge), a single input field with
// placeholder text and no floating label, a compact inline `− [n] +`
// stepper, and a `rounded-xl` (not circular) submit button. Rebuilt to
// match; every `fm-add-item-bar-*` `Key` is unchanged so existing tests
// (`add_item_bar_test.dart`,
// `shopping_list_page_add_bar_keyboard_test.dart`/`_add_item_quantity_test`)
// still address the same controls.
library;

import 'package:flutter/material.dart';

import '../../models/shopping_item.dart' show kMaxItemNameLength;
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

/// The shopping-list screen's floating add-item dock: a name field, a
/// compact quantity stepper (enabled once a name is typed), and a submit
/// button.
class FmAddItemBar extends StatefulWidget {
  const FmAddItemBar({
    required this.onSubmit,
    this.onAbandon,
    this.suggestions = const <String>[],
    this.onQueryChanged,
    this.showQuantity = true,
    this.hintText = 'Add item name (e.g. Oat milk)...',
    this.maxLength = kMaxItemNameLength,
    this.demoText,
    super.key,
  });

  /// Text shown in the name field without being typed by the user (the guided tour's example).
  /// While non-null the field shows it; when it goes back to null the field is cleared, if it
  /// still holds the example. Never submitted.
  final String? demoText;

  /// Whether to show the quantity stepper. The recipe categories page reuses this bar for a name only.
  final bool showQuantity;

  /// The name field's hint.
  final String hintText;

  /// The longest name the field accepts.
  final int maxLength;

  /// Item names to offer as one-tap chips above the name field (premium smart suggestions, #77).
  /// Empty — always, for a free user — draws no suggestion row at all, so the bar is exactly as
  /// before. Tapping a chip adds that Item with the current quantity, as if it had been typed and
  /// the submit button pressed. Which names to offer is the caller's decision.
  final List<String> suggestions;

  /// Invoked whenever the name field's text or focus changes, so the caller can look up
  /// [suggestions] for what is being typed. Not invoked for selection-only changes.
  final void Function(String text, {required bool focused})? onQueryChanged;

  /// Invoked with the trimmed item name, the current quantity (`newItemQty`,
  /// default `1`, floored at `0`), and which control triggered the submit —
  /// the keyboard (either field's `onSubmitted`) or the submit button (spec
  /// 018 `item_added`'s `submit_method`). Never invoked for an
  /// empty/whitespace-only name.
  final void Function(String name, int quantity, {required bool viaKeyboard}) onSubmit;

  /// Invoked when the name field loses focus with no submit having happened
  /// since it gained focus (spec 018 `add_abandoned`). Optional — omitted in
  /// contexts (e.g. `FmShoppingEmptyState`'s single "add a staple" field)
  /// that don't use this widget's own focus-loss detection.
  final VoidCallback? onAbandon;

  @override
  State<FmAddItemBar> createState() => _FmAddItemBarState();
}

class _FmAddItemBarState extends State<FmAddItemBar> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _qtyController = TextEditingController(text: '1');
  final FocusNode _nameFocusNode = FocusNode();

  /// True from the moment the name field gains focus until either a submit
  /// happens or focus is lost — tracks whether this focus session already
  /// produced a submit, so losing focus without one fires `onAbandon` at
  /// most once per focus session.
  bool _submittedThisFocusSession = false;

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_onChanged);
    _nameFocusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(FmAddItemBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final String? demo = widget.demoText;
    if (demo != null) {
      if (_nameController.text != demo) _nameController.text = demo;
    } else if (oldWidget.demoText != null && _nameController.text == oldWidget.demoText) {
      _nameController.clear();
    }
  }

  @override
  void dispose() {
    _nameController.removeListener(_onChanged);
    _nameFocusNode.removeListener(_onFocusChanged);
    _nameController.dispose();
    _qtyController.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    _reportQuery();
    if (_nameFocusNode.hasFocus) {
      _submittedThisFocusSession = false;
      return;
    }
    if (!_submittedThisFocusSession) {
      widget.onAbandon?.call();
    }
  }

  void _onChanged() {
    _reportQuery();
    setState(() {});
  }

  String? _lastReportedText;
  bool? _lastReportedFocus;

  void _reportQuery() {
    final String text = _nameController.text;
    final bool focused = _nameFocusNode.hasFocus;
    if (text == _lastReportedText && focused == _lastReportedFocus) {
      return;
    }
    _lastReportedText = text;
    _lastReportedFocus = focused;
    widget.onQueryChanged?.call(text, focused: focused);
  }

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

  void _submit({required bool viaKeyboard}) {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      return;
    }
    final int quantity = _qty;
    _submittedThisFocusSession = true;
    _nameController.clear();
    _qtyController.text = '1';
    widget.onSubmit(name, quantity, viaKeyboard: viaKeyboard);
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final bool canSubmit = _canSubmit;
    final Widget fields = Row(
      spacing: 8,
      children: [
        Expanded(child: _nameField(colors)),
        if (widget.showQuantity) _qtyStepper(colors, canSubmit),
        _submitButton(colors, canSubmit),
      ],
    );

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(FmRadius.cardOuter),
        border: Border.all(color: colors.outlineVariant),
        boxShadow: FmShadow.subtle,
      ),
      // One Column whether or not there are chips, with `fields` always in the same slot. Swapping
      // `fields` between being the child and being a Column child rebuilt the name field the first
      // time a typed character matched a suggestion, which closed the keyboard.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.suggestions.isEmpty) const SizedBox.shrink() else _suggestionRow(colors),
          fields,
        ],
      ),
    );
  }

  /// One horizontally scrolling row, so any number of suggestions takes the same height.
  /// Each chip is 36dp drawn inside a 48dp tap target.
  Widget _suggestionRow(FmColorScheme colors) {
    return SizedBox(
      key: const Key('fm-add-item-bar-suggestions'),
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: widget.suggestions.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, int i) {
          final String name = widget.suggestions[i];
          return Semantics(
            button: true,
            label: 'Add $name',
            excludeSemantics: true,
            onTap: () => _addSuggestion(name),
            child: GestureDetector(
              key: Key('fm-add-item-bar-suggestion-$name'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _addSuggestion(name),
              child: Container(
                height: 48,
                alignment: Alignment.center,
                child: Container(
                  height: 36,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Text(
                    name,
                    maxLines: 1,
                    style: FmTypography.addBarInput.copyWith(color: colors.onSurface),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _addSuggestion(String name) {
    _nameController.text = name;
    _submit(viaKeyboard: false);
  }

  Widget _nameField(FmColorScheme colors) {
    return Container(
      height: 44,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TextField(
        key: const Key('fm-add-item-bar-name'),
        controller: _nameController,
        focusNode: _nameFocusNode,
        onSubmitted: (_) => _submit(viaKeyboard: true),
        // Bug #14 (2026-09-26 QA pass): `.next` showed the "next field"
        // keyboard glyph, but onSubmitted above actually submits the item
        // directly -- there's no second field this moves focus to.
        textInputAction: TextInputAction.done,
        maxLength: widget.maxLength,
        style: FmTypography.addBarInput.copyWith(color: colors.onSurface),
        decoration: InputDecoration(
          isDense: true,
          isCollapsed: true,
          counterText: '',
          border: InputBorder.none,
          hintText: widget.hintText,
          hintStyle: FmTypography.addBarInput.copyWith(color: colors.textFaint),
        ),
      ),
    );
  }

  Widget _qtyStepper(FmColorScheme colors, bool enabled) {
    return AnimatedOpacity(
      key: const Key('fm-add-item-bar-qty-field-opacity'),
      opacity: enabled ? 1 : 0.5,
      duration: FmMotion.addButtonBg,
      curve: FmMotion.addButtonBgCurve,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _miniStepButton(
              colors,
              key: const Key('fm-add-item-bar-qty-dec'),
              enabled: enabled && _canDecrement,
              up: false,
              onTap: () => _adjustQty(-1),
            ),
            SizedBox(
              width: 28,
              child: TextField(
                key: const Key('fm-add-item-bar-qty'),
                controller: _qtyController,
                enabled: enabled,
                onSubmitted: (_) => _submit(viaKeyboard: true),
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                style: FmTypography.addBarQtyInput.copyWith(color: colors.onSurface),
                decoration: const InputDecoration(
                  isDense: true,
                  isCollapsed: true,
                  border: InputBorder.none,
                ),
              ),
            ),
            _miniStepButton(
              colors,
              key: const Key('fm-add-item-bar-qty-inc'),
              enabled: enabled,
              up: true,
              onTap: () => _adjustQty(1),
            ),
          ],
        ),
      ),
    );
  }

  /// STITCH-HANDOVER.md §2.5: a small `rounded-lg` square button with its
  /// own `shadow-sm`, not a bare chevron in an unstyled column slot.
  Widget _miniStepButton(
    FmColorScheme colors, {
    required Key key,
    required bool enabled,
    required bool up,
    required VoidCallback onTap,
  }) {
    // Bug #13 (2026-09-26 QA pass): a full accessibility-tree dump found
    // these steppers had no clickable nodes at all, despite being visually
    // tappable — a bare GestureDetector around a CustomPaint exposes
    // nothing to a screen reader on its own.
    return Semantics(
      button: true,
      enabled: enabled,
      label: up ? 'Increase quantity' : 'Decrease quantity',
      onTap: enabled ? onTap : null,
      child: GestureDetector(
        key: key,
        onTap: enabled ? onTap : null,
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(8),
            boxShadow: FmShadow.card,
          ),
          child: CustomPaint(
            size: const Size(14, 14),
            painter: up
                ? _PlusPainter(color: enabled ? colors.textSecondary : colors.textDisabled)
                : _MinusPainter(color: enabled ? colors.textSecondary : colors.textDisabled),
          ),
        ),
      ),
    );
  }

  Widget _submitButton(FmColorScheme colors, bool canSubmit) {
    return GestureDetector(
      key: const Key('fm-add-item-bar-submit'),
      onTap: canSubmit ? () => _submit(viaKeyboard: false) : null,
      child: AnimatedContainer(
        duration: FmMotion.addButtonBg,
        curve: FmMotion.addButtonBgCurve,
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          // STITCH-HANDOVER.md §2.5: a rounded square (`rounded-xl`, 12px),
          // not a true circle.
          //
          // Light theme uses the Stitch add button's own fill (`sprout-700`,
          // #276735), a shade lighter than `colors.primary` (#1F642E).
          // Always green, even with an empty field (tapping it is still a
          // no-op then) — matches the Stitch design.
          color: Theme.of(context).brightness == Brightness.light ? const Color(0xFF276735) : colors.primary,
          borderRadius: BorderRadius.circular(12),
        ),
        child: CustomPaint(
          size: const Size(24, 24),
          painter: _PlusPainter(color: colors.onPrimary),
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

/// The compact stepper's decrement glyph — `M5 12h14`, 24x24 viewBox,
/// `stroke-width:2.6` (STITCH-HANDOVER.md §2.5: a plain "−", not a chevron —
/// the real dock's stepper is a horizontal `− [n] +` row, not a vertical
/// up/down pair).
class _MinusPainter extends CustomPainter {
  const _MinusPainter({required this.color});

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
    canvas.drawLine(Offset(x(5), y(12)), Offset(x(19), y(12)), paint);
  }

  @override
  bool shouldRepaint(_MinusPainter oldDelegate) => oldDelegate.color != color;
}
