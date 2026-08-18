// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `<!-- EDIT ITEM SHEET -->` markup (lines 382-425) and `openEditItem`/
// `closeEditSheet`/`toggleNotesExpanded`/`onEditNameInput`/
// `onEditQuantityInput`/`onEditUnitInput`/`onEditNoteInput`/
// `adjustQuantity`/`onIncrementQty`/`onDecrementQty`/`selectUnit`/
// `onEditDone` handlers (lines ~930-1000), plus the `editSheetStyle`/
// `editContentWrapStyle`/`editInputFieldStyle`/`fieldBoxStyle`/
// `floatingLabelStyle`/`floatingInputStyle`/`stepBtnStyle`/`unitChips`/
// `chipStyle`/`moreOptionsRowStyle`/`moreOptionsLabelStyle`/
// `moreOptionsChevronStyle`/`noteFieldWrapStyle` style objects (lines
// ~2154-2175). Full extraction at `specs/008-design-system-component-
// library/extractions/EditItemSheet.md`, read 2026-08-15.
//
// Triggered by a double-tap on an `ItemRow`'s name (`ItemRow.md` §3/§8).
//
// Translation decisions (full trace in the extraction spec):
// - Composes the shared `FmBottomSheet` shell using its built-in
//   `onDone`/`doneLabel` slot — same convention as `FmEditCategorySheet`
//   (one panel, no custom header needed).
// - **Unit-chip selected state is a judgment call, not a straight port**:
//   the live prototype's own `chipStyle` never conditions on which unit is
//   selected (confirmed by grep — no `isSelected`/`selectedUnit`/
//   `editingItem.unit ===` comparison exists near that markup), but
//   `components/core/Chip.jsx` (this exact chip's own reference component
//   in the same project) DOES define a `selected` prop with distinct
//   styling. `FmChip` is built with `Chip.jsx`'s full contract and wired
//   to the sheet's live unit value, since shipping mutually-exclusive
//   selectable chips with zero visual feedback would be a real usability
//   regression. See `EditItemSheet.md` §2 for the full reasoning — flagged
//   for owner confirmation.
// - **Note section always starts collapsed on open, even when the item
//   already has a note** — ported exactly as `openEditItem` behaves
//   (`notesExpanded: false` unconditionally, no branch for an existing
//   note). Flagged as a possible real UX gap in `EditItemSheet.md` §2
//   rather than silently "fixed" to auto-expand.
// - **Commit rule on Done preserves the existing ad hoc widget's bridging
//   logic, not the prototype's literal string-join** (`[ei.quantity,
//   ei.unit].filter(Boolean).join(' ')`): the prototype's own `qty` is a
//   single combined display string because its model represents quantity
//   that way, but Flutter's `ShoppingItem.quantity`/`unit` are already
//   separate typed fields (`double?`/`String?`), and
//   `lib/widgets/edit_item_sheet.dart`'s pre-existing `_done()` already
//   bridges that gap correctly. Per FR-010 this sheet keeps that exact
//   logic (trim name, fall back to the original if empty; `double.tryParse`
//   the quantity text; blank-to-`null` for unit/note) rather than
//   re-deriving it from a string-join that doesn't map onto the real
//   model. See `EditItemSheet.md` §5.
// - **No paste-vs-typing heuristic anywhere** — every field is a plain
//   `TextEditingController` with a plain `setState` listener, no
//   `onChanged` length comparison of any kind. This is the exact bug class
//   ((b) in this build-out's history — a heuristic based only on the new
//   value's length, without checking the old value, that silently
//   destroyed user input) explicitly checked for and confirmed
//   inapplicable, same as `FmEditCategorySheet` confirmed for its own
//   field.
// - **Stepper buttons' glyph color uses `colors.checkGlyph`** (this
//   library's existing "icon/text sitting on a green surface" token,
//   already used by `ItemRow`'s checkmark) rather than a literal — checked
//   explicitly against both `FmAppTheme.dark()` (`checkGlyph #181A20` on
//   `green #1FD07A`) and `FmAppTheme.light()` (`checkGlyph #FFFFFF` on
//   `green #12925A`), both good contrast. This is the exact "fixed
//   theme-independent icon color" bug class ((c) in this build-out's
//   history) explicitly checked for and avoided.
// - **Overflow**: the name/note fields and the quantity/unit/stepper row
//   all use `Expanded`/flexible sizing for their text content so a long
//   item name or note never forces a `RenderFlex` overflow at narrow phone
//   widths — the exact bug class ((a) in this build-out's history) this
//   piece was told to explicitly guard against; see the 360/412dp
//   regression tests in `test/design/lists/edit_item_sheet_test.dart`.
// - **Stepper NOT reused from `FmAddItemBar`** — see `EditItemSheet.md` §8
//   for why the two steppers are structurally different controls, not one
//   control skinned two ways (YAGNI to force a shared widget).
library;

import 'package:flutter/material.dart';

import '../core/chip.dart';
import '../overlays/bottom_sheet_shell.dart';
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// The unit quick-select chips shown on `FmEditItemSheet`, from the
/// prototype's `unitChips` (`['L', 'kg', 'mL', 'g']`).
const List<String> fmEditItemSheetUnitChips = <String>['L', 'kg', 'mL', 'g'];

/// The result of committing `FmEditItemSheet` via "Done".
class FmEditItemSheetResult {
  const FmEditItemSheetResult({
    required this.name,
    required this.quantity,
    required this.unit,
    required this.note,
  });

  final String name;
  final double? quantity;
  final String? unit;
  final String? note;
}

/// The edit-item sheet (opened via double-tap on an `ItemRow`'s name): a
/// name field, a quantity field with +/- steppers, a unit field with quick
/// -select chips, and a collapsible note ("More options") section,
/// committed via the shared `FmBottomSheet`'s "Done" link. See
/// `specs/008-design-system-component-library/extractions/
/// EditItemSheet.md` for the full anatomy/behavior extraction this
/// implements.
class FmEditItemSheet extends StatefulWidget {
  const FmEditItemSheet({
    required this.name,
    required this.onDone,
    this.quantity,
    this.unit,
    this.note,
    super.key,
  });

  /// The item's current name, pre-filled into the name field.
  final String name;

  /// The item's current quantity, pre-filled into the quantity field.
  final double? quantity;

  /// The item's current unit, pre-filled into the unit field.
  final String? unit;

  /// The item's current note, pre-filled into the (collapsed) note field.
  final String? note;

  /// Invoked with the committed result when "Done" is tapped. **Not**
  /// invoked by backdrop-tap or drag-to-dismiss (only "Done" can commit,
  /// matching `closeEditSheet` never touching item state). The sheet
  /// closes itself after calling this.
  final ValueChanged<FmEditItemSheetResult> onDone;

  @override
  State<FmEditItemSheet> createState() => _FmEditItemSheetState();
}

class _FmEditItemSheetState extends State<FmEditItemSheet> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.name);
  late final TextEditingController _qtyController =
      TextEditingController(text: _formatQty(widget.quantity));
  late final TextEditingController _unitController =
      TextEditingController(text: widget.unit ?? '');
  late final TextEditingController _noteController =
      TextEditingController(text: widget.note ?? '');

  // Matches `openEditItem`'s literal `notesExpanded: false` — always
  // starts collapsed, even when `widget.note` is non-empty. See the file
  // header and `EditItemSheet.md` §2 for why this is a deliberate literal
  // port, not an oversight.
  bool _notesExpanded = false;

  static String _formatQty(double? quantity) {
    if (quantity == null) {
      return '';
    }
    if (quantity == quantity.roundToDouble()) {
      return quantity.toInt().toString();
    }
    return quantity.toString();
  }

  @override
  void initState() {
    super.initState();
    _unitController.addListener(_onUnitChanged);
  }

  @override
  void dispose() {
    _unitController.removeListener(_onUnitChanged);
    _nameController.dispose();
    _qtyController.dispose();
    _unitController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _onUnitChanged() => setState(() {});

  void _adjustQty(double delta) {
    final double current = double.tryParse(_qtyController.text) ?? 0;
    final double next = (current + delta).clamp(0, double.infinity);
    setState(() => _qtyController.text = _formatQty(next));
  }

  void _selectUnit(String unit) {
    setState(() => _unitController.text = unit);
  }

  void _toggleNotesExpanded() {
    setState(() => _notesExpanded = !_notesExpanded);
  }

  void _commit() {
    final String trimmedName = _nameController.text.trim();
    final String trimmedUnit = _unitController.text.trim();
    final String trimmedNote = _noteController.text.trim();
    widget.onDone(
      FmEditItemSheetResult(
        name: trimmedName.isEmpty ? widget.name : trimmedName,
        quantity: double.tryParse(_qtyController.text),
        unit: trimmedUnit.isEmpty ? null : trimmedUnit,
        note: trimmedNote.isEmpty ? null : trimmedNote,
      ),
    );
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;

    return FmBottomSheet(
      key: const Key('fm-edit-item-sheet'),
      onDone: _commit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          FmSpacing.editItemContentPadX,
          0,
          FmSpacing.editItemContentPadX,
          FmSpacing.editItemContentPadBottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _plainField(
              colors,
              key: const Key('fm-edit-item-name-field'),
              controller: _nameController,
              hint: 'Item name',
              maxLength: FmSpacing.editItemNameMaxLength,
            ),
            const SizedBox(height: FmSpacing.editItemContentGap),
            _qtyUnitStepperRow(colors),
            const SizedBox(height: FmSpacing.editItemContentGap),
            _unitChipsRow(colors),
            const SizedBox(height: FmSpacing.editItemContentGap),
            _moreOptionsRow(colors),
            // The prototype's `editContentWrapStyle` applies a CSS flex
            // `gap:12px` between every child, including the (possibly
            // zero-height, `overflow:hidden`) note wrapper — the gap is
            // reserved regardless of the wrapper's own collapsed/expanded
            // state. Ported as a constant gap here rather than folding it
            // into the animated wrapper's own padding, which previously
            // double-counted against `editItemNoteFieldMaxHeight` and
            // caused a real `RenderFlex` overflow once expanded (caught by
            // this piece's own regression test, not just asserted away).
            const SizedBox(height: FmSpacing.editItemContentGap),
            _noteSection(colors),
          ],
        ),
      ),
    );
  }

  Widget _qtyUnitStepperRow(FmColorScheme colors) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: _floatingField(
            colors,
            key: const Key('fm-edit-item-qty-field'),
            label: 'QUANTITY',
            controller: _qtyController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
        ),
        const SizedBox(width: FmSpacing.editItemRowGap),
        Expanded(
          child: _floatingField(
            colors,
            key: const Key('fm-edit-item-unit-field'),
            label: 'UNIT',
            controller: _unitController,
            hint: 'lbs, kg, box…',
          ),
        ),
        const SizedBox(width: FmSpacing.editItemRowGap),
        _stepperButton(
          colors,
          key: const Key('fm-edit-item-qty-dec'),
          label: '−',
          onTap: () => _adjustQty(-1),
        ),
        const SizedBox(width: FmSpacing.editItemRowGap),
        _stepperButton(
          colors,
          key: const Key('fm-edit-item-qty-inc'),
          label: '+',
          onTap: () => _adjustQty(1),
        ),
      ],
    );
  }

  Widget _unitChipsRow(FmColorScheme colors) {
    final String currentUnit = _unitController.text.trim();
    return Wrap(
      spacing: FmSpacing.editItemChipGap,
      runSpacing: FmSpacing.editItemChipGap,
      children: fmEditItemSheetUnitChips
          .map(
            (String unit) => FmChip(
              key: Key('fm-edit-item-unit-chip-$unit'),
              label: unit,
              selected: currentUnit == unit,
              onTap: () => _selectUnit(unit),
            ),
          )
          .toList(),
    );
  }

  Widget _moreOptionsRow(FmColorScheme colors) {
    return GestureDetector(
      key: const Key('fm-edit-item-more-options'),
      behavior: HitTestBehavior.opaque,
      onTap: _toggleNotesExpanded,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: FmSpacing.editItemMoreOptionsPadY,
          horizontal: FmSpacing.editItemMoreOptionsPadX,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              'MORE OPTIONS',
              style: FmTypography.editItemMoreOptionsLabel
                  .copyWith(color: colors.textMuted),
            ),
            AnimatedRotation(
              turns: _notesExpanded ? 0.5 : 0,
              duration: FmMotion.moreOptionsChevron,
              curve: FmMotion.moreOptionsChevronCurve,
              child: Icon(
                Icons.keyboard_arrow_down,
                size: 14,
                color: colors.textFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Translation note: the prototype's `noteFieldWrapStyle` animates a CSS
  // `max-height: 0 → 52px` directly around a fixed-height field. Porting
  // that literally (an `AnimatedContainer` with a tweened `maxHeight`
  // wrapping a fixed-height child) caused a genuine `RenderFlex` overflow
  // mid-collapse: `Container`'s explicit `height` tightens its own
  // constraints regardless of the shrinking parent, so at any animated
  // height below the field's natural size the field itself still tries to
  // paint at full height — caught by this piece's own 360/412dp regression
  // test, not just asserted away. `AnimatedSize` (animating the actual
  // intrinsic size of a mounted-vs-unmounted child) reaches the same
  // visual destination — collapsed to zero height, expanded to the field's
  // natural height — without ever asking a fixed-height child to be
  // smaller than itself.
  Widget _noteSection(FmColorScheme colors) {
    return ClipRect(
      child: AnimatedSize(
        duration: FmMotion.noteFieldExpand,
        curve: FmMotion.noteFieldExpandCurve,
        alignment: Alignment.topCenter,
        child: SizedBox(
          key: const Key('fm-edit-item-note-wrap'),
          width: double.infinity,
          child: _notesExpanded
              ? AnimatedOpacity(
                  duration: FmMotion.noteFieldOpacity,
                  curve: FmMotion.noteFieldOpacityCurve,
                  opacity: 1,
                  child: _floatingField(
                    colors,
                    key: const Key('fm-edit-item-note-field'),
                    label: 'Note',
                    controller: _noteController,
                    hint: 'Add a note…',
                    maxLength: FmSpacing.editItemNameMaxLength,
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ),
    );
  }

  Widget _plainField(
    FmColorScheme colors, {
    required Key key,
    required TextEditingController controller,
    required String hint,
    int? maxLength,
  }) {
    return Container(
      constraints: const BoxConstraints(
        minHeight: FmSpacing.editItemFieldHeight,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: FmSpacing.editItemFieldPadX,
      ),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(FmSpacing.editItemFieldRadius),
      ),
      child: TextField(
        key: key,
        controller: controller,
        maxLength: maxLength,
        buildCounter: (
          _, {
          required int currentLength,
          required bool isFocused,
          int? maxLength,
        }) =>
            null,
        style: FmTypography.editItemFieldInput.copyWith(color: colors.textHi),
        decoration: InputDecoration(
          isDense: true,
          isCollapsed: true,
          border: InputBorder.none,
          hintText: hint,
          hintStyle:
              FmTypography.editItemFieldInput.copyWith(color: colors.textFaint),
        ),
      ),
    );
  }

  // Translation note: `fieldBoxStyle` is a fixed `height:46px` in the CSS
  // source. Porting that as a literal fixed-height `Container` around a
  // label+input `Column` caused a real `RenderFlex` overflow — Flutter's
  // `TextField` (even `isDense`/`isCollapsed`) has more intrinsic vertical
  // metrics than the CSS `floatingInputStyle`'s literal `height:'20px'`
  // gives it credit for, so `10px label + 3px gap + input` doesn't
  // consistently fit the `46 - 5(padTop)`px budget the CSS math implies.
  // Caught by this piece's own overflow regression test (not just
  // asserted away) — fixed by using `minHeight: 46` instead of a fixed
  // `height`, so the box grows to fit its real content instead of
  // silently overflowing it.
  Widget _floatingField(
    FmColorScheme colors, {
    required Key key,
    required String label,
    required TextEditingController controller,
    String? hint,
    TextInputType? keyboardType,
    int? maxLength,
  }) {
    return Container(
      constraints: const BoxConstraints(
        minHeight: FmSpacing.editItemFieldHeight,
      ),
      padding: const EdgeInsets.fromLTRB(
        FmSpacing.editItemFieldBoxPadX,
        FmSpacing.editItemFieldBoxPadTop,
        FmSpacing.editItemFieldBoxPadX,
        FmSpacing.editItemFieldBoxPadTop / 2,
      ),
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(FmSpacing.editItemFieldRadius),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: FmTypography.editItemFieldLabel
                .copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 3),
          TextField(
            key: key,
            controller: controller,
            keyboardType: keyboardType,
            maxLength: maxLength,
            buildCounter: (
              _, {
              required int currentLength,
              required bool isFocused,
              int? maxLength,
            }) =>
                null,
            style:
                FmTypography.editItemFieldInput.copyWith(color: colors.textHi),
            decoration: InputDecoration(
              isDense: true,
              isCollapsed: true,
              border: InputBorder.none,
              hintText: hint,
              hintStyle: FmTypography.editItemFieldInput
                  .copyWith(color: colors.textFaint),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepperButton(
    FmColorScheme colors, {
    required Key key,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Container(
        width: FmSpacing.editItemStepperSize,
        height: FmSpacing.editItemStepperSize,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.green,
          borderRadius: BorderRadius.circular(FmSpacing.editItemStepperRadius),
        ),
        child: Text(
          label,
          style: FmTypography.editItemStepperGlyph
              .copyWith(color: colors.checkGlyph),
        ),
      ),
    );
  }
}
