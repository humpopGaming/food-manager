// STITCH-HANDOVER.md §7/§8 (round 7, 2026-09-15): rebuilt from scratch
// against the real Stitch-generated "Edit Item Drawer - Sprout Market"
// screen (`.gstack/browse-reports/stitch-check/html/edit-item-drawer.html`,
// `id="edit-item-modal"`), replacing both the earlier spec-008 port of this
// file (traced to the pre-Stitch `Food Manager.dc.html` prototype) AND the
// separate dark, disconnected bespoke widget that was actually wired up —
// `lib/widgets/edit_item_sheet.dart`'s `EditItemSheet`/`showEditItemSheet`,
// same "hardcoded dark hex, never Stitch-traced" pattern the retired Share
// List Sheet had (STITCH-HANDOVER.md §6). That widget has been retired;
// this is now the one real, wired implementation, opened from
// `ShoppingListPage._handleNameDoubleTap` via `showFmEditItemSheet`.
//
// New in this round, all real Stitch markup, none invented:
// - A category selector row (icon badge + name + chevron) — the old
//   `lib/widgets/` sheet had this as a `PopupMenuButton`-based dropdown
//   with no Stitch counterpart to trace; this one matches Stitch's visual
//   (button styling) while opening a bespoke picker sheet for the actual
//   selection UI, since Stitch's own screen never shows that open state.
// - A name-field clear ("x") button inside the field.
// - A bordered "More Options" card (was a bare label row before).
// - A "Delete Item" footer action, wired to a new required [onDelete]
//   callback — `ShoppingListPage` already has swipe-to-delete
//   (`Dismissible`/`_deleteItem`, with its own undo toast); this button
//   invokes the exact same flow as an alternative entry point, not a new
//   deletion behavior.
//
// Deliberately NOT built — flagged, not silently dropped:
// - Stitch's "Mark as staple item" toggle row. `ShoppingItem` has no
//   `isStaple` (or equivalent) field anywhere in the data model — adding
//   one would mean a real schema/persistence change across
//   `ShoppingListRepository`/`json_store.dart`, well outside a visual
//   restyle and a YAGNI violation absent a product ask. Omitted entirely
//   rather than faked as a checkbox with nowhere to persist to.
// - Stitch's literal unit-pill vocabulary ("bunch", "pcs", "bag", "box",
//   "lb") is specific to its own mock item (kale) and not a general-purpose
//   default set. Kept this app's existing, item-agnostic default chips
//   (`fmEditItemSheetUnitChips` — L / kg / mL / g, spec 008) restyled to
//   Stitch's pill treatment, plus a "Custom" chip (new) that opens a small
//   dialog for any other unit — Stitch's own "custom..." chip, given real
//   behavior since the static mock doesn't define one.
// - Quantity is stepper-only (no direct numeric text entry), matching
//   Stitch's real markup exactly (`<span id="edit-item-qty">`, not an
//   `<input>`) and the behavior the previously-live `lib/widgets/
//   edit_item_sheet.dart` already had (int, floored at 1 — spec 015 US3,
//   pre-landing review) — not a regression, a straight port of both.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/shopping_item.dart' show kMaxItemNameLength;
import '../theme.dart';
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

/// The unit quick-select chips shown on `FmEditItemSheet`'s Quantity & Unit
/// row (spec 008's `unitChips`, kept — see file header for why Stitch's own
/// item-specific pill labels weren't ported instead).
const List<String> fmEditItemSheetUnitChips = <String>['L', 'kg', 'mL', 'g'];

/// A category the edit sheet's category selector can offer — a
/// presentation-only DTO (repository/service separation: this file stays
/// decoupled from `models/category.dart`, same convention as
/// `FmCollaboratorPerson` for the Share List Sheet).
@immutable
class FmEditItemCategoryOption {
  const FmEditItemCategoryOption({
    required this.id,
    required this.name,
    required this.icon,
  });

  final String id;
  final String name;

  /// Leading emoji, e.g. from `categoryIconFor` (`design/list/
  /// category_header.dart`) — this file doesn't own category-name
  /// knowledge, same convention as `FmCategoryHeader.icon`.
  final String icon;
}

/// The result of committing `FmEditItemSheet` via "Save Changes".
@immutable
class FmEditItemSheetResult {
  const FmEditItemSheetResult({
    required this.name,
    required this.categoryId,
    required this.quantity,
    required this.unit,
    required this.note,
  });

  final String name;
  final String categoryId;
  final double? quantity;
  final String? unit;
  final String? note;
}

/// The Edit Item drawer (opened via double-tap on an `ItemRow`'s name): a
/// name field, a category selector, a quantity stepper + unit chips, a
/// collapsible "More Options" note section, and Save Changes / Delete Item
/// footer actions. See this file's header for the full anatomy/decision
/// trace against `edit-item-drawer.html`.
class FmEditItemSheet extends StatefulWidget {
  const FmEditItemSheet({
    required this.listName,
    required this.name,
    required this.categoryId,
    required this.categories,
    required this.onDone,
    required this.onDelete,
    this.quantity,
    this.unit,
    this.note,
    super.key,
  });

  /// Shown in the header subtitle, alongside the current category name:
  /// "{listName} • {categoryName}".
  final String listName;

  /// The item's current name, pre-filled into the name field.
  final String name;

  /// The item's current category, pre-selected in the category selector.
  final String categoryId;

  /// Every category the picker can offer (spec 015 US2: every existing
  /// category, including ones with no items on this list yet, no "create
  /// new category" option).
  final List<FmEditItemCategoryOption> categories;

  /// The item's current quantity, pre-filled into the stepper.
  final double? quantity;

  /// The item's current unit, pre-filled/pre-selected.
  final String? unit;

  /// The item's current note, pre-filled into the (collapsed) note field.
  final String? note;

  /// Invoked with the committed result when "Save Changes" is tapped. The
  /// sheet closes itself after calling this.
  final ValueChanged<FmEditItemSheetResult> onDone;

  /// Invoked when "Delete Item" is tapped, after the sheet closes itself —
  /// the caller runs its existing delete flow (see file header).
  final VoidCallback onDelete;

  @override
  State<FmEditItemSheet> createState() => _FmEditItemSheetState();
}

class _FmEditItemSheetState extends State<FmEditItemSheet> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.name);
  late final FocusNode _nameFocusNode = FocusNode();
  late final TextEditingController _noteController =
      TextEditingController(text: widget.note ?? '');

  // Floored at 1 (spec 015 US3, pre-landing review) — matches the
  // previously-live widget's own stepper floor, and Stitch's own markup
  // (a plain <span>, not an <input>) has no path to a sub-1/decimal value
  // at all. See file header.
  late int _qty =
      widget.quantity == null ? 1 : widget.quantity!.round().clamp(1, 999999999);
  late String _unit = widget.unit ?? '';
  late String _selectedCategoryId = widget.categoryId;

  // Always starts collapsed, even when `widget.note` is non-empty — ported
  // from the spec-008 extraction's `notesExpanded: false` convention this
  // file already followed.
  bool _notesExpanded = false;

  @override
  void initState() {
    super.initState();
    // Drives the name field's focus-only clear button (below) and the
    // Save button's disabled-when-empty state (found 2026-09-18 QA).
    _nameController.addListener(() => setState(() {}));
    _nameFocusNode.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocusNode.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _bumpQty(int delta) {
    // Same light tier as any other quick, frequent single-tap control
    // (MOTION-HAPTICS-SOUND-AUDIT.md §5).
    HapticFeedback.selectionClick();
    setState(() => _qty = (_qty + delta).clamp(1, 999999999));
  }

  void _selectUnit(String unit) {
    HapticFeedback.selectionClick();
    setState(() => _unit = unit);
  }

  Future<void> _pickCustomUnit() async {
    final TextEditingController controller = TextEditingController(
      text: fmEditItemSheetUnitChips.contains(_unit) ? '' : _unit,
    );
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        final FmColorScheme colors = dialogContext.fmColors;
        return AlertDialog(
          backgroundColor: colors.surfaceContainerLowest,
          title: Text(
            'Custom unit',
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: TextStyle(fontFamily: FmTypography.bodyFontFamily, color: colors.onSurface),
            decoration: const InputDecoration(hintText: 'e.g. box, lb, bunch'),
            onSubmitted: (String value) => Navigator.of(dialogContext).pop(value),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(controller.text),
              child: const Text('Set'),
            ),
          ],
        );
      },
    );
    if (result != null && result.trim().isNotEmpty) {
      setState(() => _unit = result.trim());
    }
  }

  Future<void> _pickCategory() async {
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => Theme(
        data: FmAppTheme.of(Theme.of(context).brightness),
        child: _CategoryPickerSheet(
          categories: widget.categories,
          selectedCategoryId: _selectedCategoryId,
        ),
      ),
    );
    if (picked != null) {
      HapticFeedback.selectionClick();
      setState(() => _selectedCategoryId = picked);
    }
  }

  void _toggleNotesExpanded() {
    setState(() => _notesExpanded = !_notesExpanded);
  }

  bool get _canSave => _nameController.text.trim().isNotEmpty;

  void _save() {
    final String trimmedName = _nameController.text.trim();
    // Clearing the name field must NOT silently fall back to the
    // original name on Save — the only way to remove an item once its
    // name is cleared is Delete Item, not a no-op Save (found 2026-09-18
    // QA). The Save button below is already disabled whenever this is
    // empty; this guard is defense-in-depth against a direct `_save()`
    // call (e.g. `TextField.onSubmitted`).
    if (!_canSave) {
      return;
    }
    final String trimmedNote = _noteController.text.trim();
    widget.onDone(
      FmEditItemSheetResult(
        name: trimmedName,
        categoryId: _selectedCategoryId,
        quantity: _qty.toDouble(),
        unit: _unit.trim().isEmpty ? null : _unit.trim(),
        note: trimmedNote.isEmpty ? null : trimmedNote,
      ),
    );
    Navigator.of(context).maybePop();
  }

  void _delete() {
    // Same medium-weight haptic as every other delete confirmation in the
    // app (MOTION-HAPTICS-SOUND-AUDIT.md §5).
    HapticFeedback.mediumImpact();
    Navigator.of(context).maybePop();
    widget.onDelete();
  }

  FmEditItemCategoryOption? get _selectedCategory {
    for (final FmEditItemCategoryOption option in widget.categories) {
      if (option.id == _selectedCategoryId) {
        return option;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
        child: Container(
          key: const Key('fm-edit-item-sheet'),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            border: Border(top: BorderSide(color: colors.surfaceContainerHigh)),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: FmShadow.sheet,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _dragHandle(colors),
              _header(colors),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _nameField(colors),
                      const SizedBox(height: 16),
                      _categorySelector(colors),
                      const SizedBox(height: 16),
                      _quantityUnitSection(colors),
                      const SizedBox(height: 16),
                      _moreOptionsCard(colors),
                    ],
                  ),
                ),
              ),
              _footer(colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dragHandle(FmColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Center(
        child: Container(
          width: 40,
          height: 6,
          decoration: BoxDecoration(
            color: colors.outlineVariant.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }

  Widget _header(FmColorScheme colors) {
    final String categoryName = _selectedCategory?.name ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 12, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.surfaceContainer.withValues(alpha: 0.6))),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'Edit Item',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    height: 24 / 18,
                    color: colors.onSurface,
                  ),
                ),
                Text(
                  categoryName.isEmpty ? widget.listName : '${widget.listName} • $categoryName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 36,
            height: 36,
            child: Material(
              // No permanent fill — a plain X, ripple-only on tap (found
              // 2026-09-18 QA, same fix already made on the Edit List
              // sheet's own close button).
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                key: const Key('fm-edit-item-close'),
                customBorder: const CircleBorder(),
                onTap: () => Navigator.of(context).maybePop(),
                child: Icon(Icons.close, size: 20, color: colors.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldLabel(FmColorScheme colors, String text) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: FmTypography.bodyFontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: colors.onSurfaceVariant,
      ),
    );
  }

  Widget _nameField(FmColorScheme colors) {
    // Letting `InputDecoration` own the field's box (border + fill +
    // contentPadding) rather than wrapping a `Container`-with-fixed-height
    // around an `isCollapsed` `TextField` — the latter is what left the
    // Edit List sheet's own name field text pinned to the top instead of
    // vertically centered (STITCH-HANDOVER.md's edit_list_sheet.dart fix,
    // 2026-09-17): `isCollapsed` strips the decorator's own centering
    // logic. Built the same corrected way here from the start.
    //
    // The clear ("x") button is also gated on focus now (found 2026-09-18
    // QA: it previously showed permanently, with a filled circle behind
    // it that Stitch's own markup doesn't have either — same fix already
    // made on the Edit List sheet's name field/close button).
    final OutlineInputBorder border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    );
    final bool showClear = _nameFocusNode.hasFocus && _nameController.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _fieldLabel(colors, 'Item Name'),
        const SizedBox(height: 6),
        TextField(
          key: const Key('fm-edit-item-name-field'),
          controller: _nameController,
          focusNode: _nameFocusNode,
          maxLength: kMaxItemNameLength,
          style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 15, color: colors.onSurface),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: colors.surfaceContainerLow,
            counterText: '',
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            border: border,
            enabledBorder: border,
            focusedBorder: border,
            suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            suffixIcon: showClear
                ? IconButton(
                    key: const Key('fm-edit-item-name-clear'),
                    icon: Icon(Icons.close, size: 16, color: colors.onSurfaceVariant),
                    padding: EdgeInsets.zero,
                    splashRadius: 16,
                    onPressed: _nameController.clear,
                  )
                : null,
          ),
        ),
      ],
    );
  }

  Widget _categorySelector(FmColorScheme colors) {
    final FmEditItemCategoryOption? selected = _selectedCategory;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _fieldLabel(colors, 'Category'),
        const SizedBox(height: 6),
        Material(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: const Key('fm-edit-item-category-button'),
            borderRadius: BorderRadius.circular(12),
            onTap: _pickCategory,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.secondaryFixed.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(selected?.icon ?? '🛒', style: const TextStyle(fontSize: 15)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      selected?.name ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  Icon(Icons.expand_more, size: 20, color: colors.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _quantityUnitSection(FmColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _fieldLabel(colors, 'Quantity & Unit'),
        const SizedBox(height: 8),
        // Real Stitch markup: `flex items-center gap-3` — the shorter
        // (32px) unit-pill row centers vertically against the taller
        // (48px) stepper, not top-aligned against it (found 2026-09-18
        // QA).
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Container(
              height: 48,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.surfaceContainerHigh.withValues(alpha: 0.4)),
              ),
              // Real Stitch markup (`edit-item-drawer.html`'s stepper):
              // `gap-1` (4px) between all three children — this had no
              // gap at all, the number sitting flush against both
              // buttons (found 2026-09-18 QA).
              child: Row(
                children: <Widget>[
                  _qtyStepButton(colors, key: const Key('fm-edit-item-qty-dec'), icon: Icons.remove, onTap: () => _bumpQty(-1)),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 32,
                    child: Text(
                      '$_qty',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _qtyStepButton(colors, key: const Key('fm-edit-item-qty-inc'), icon: Icons.add, onTap: () => _bumpQty(1)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (final String unit in fmEditItemSheetUnitChips) ...<Widget>[
                      _unitPill(colors, key: Key('fm-edit-item-unit-chip-$unit'), label: unit, selected: _unit == unit, onTap: () => _selectUnit(unit)),
                      const SizedBox(width: 6),
                    ],
                    _unitPill(
                      colors,
                      key: const Key('fm-edit-item-unit-chip-custom'),
                      label: fmEditItemSheetUnitChips.contains(_unit) || _unit.isEmpty ? 'custom…' : _unit,
                      selected: _unit.isNotEmpty && !fmEditItemSheetUnitChips.contains(_unit),
                      onTap: _pickCustomUnit,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _qtyStepButton(FmColorScheme colors, {required Key key, required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: colors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            boxShadow: FmShadow.card,
          ),
          child: Icon(icon, size: 18, color: colors.onSurface),
        ),
      ),
    );
  }

  Widget _unitPill(FmColorScheme colors, {required Key key, required String label, required bool selected, required VoidCallback onTap}) {
    return Material(
      color: selected ? colors.primary : colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        // Real Stitch markup: `px-3 py-2` (12px/8px) around `label-md`
        // (12px/16px line-height) text — a 32px total height, not the
        // 36px this previously used (found 2026-09-18 QA).
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? colors.onPrimary : colors.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  Widget _moreOptionsCard(FmColorScheme colors) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: colors.surfaceContainerHigh.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(16),
        color: colors.surfaceContainerLowest,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          GestureDetector(
            key: const Key('fm-edit-item-more-options'),
            behavior: HitTestBehavior.opaque,
            onTap: _toggleNotesExpanded,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.tune, size: 20, color: colors.primary),
                    const SizedBox(width: 8),
                    Text(
                      'More Options',
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ),
                AnimatedRotation(
                  turns: _notesExpanded ? 0.5 : 0,
                  duration: FmMotion.moreOptionsChevron,
                  curve: FmMotion.moreOptionsChevronCurve,
                  child: Icon(Icons.expand_more, size: 20, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          ClipRect(
            child: AnimatedSize(
              duration: FmMotion.noteFieldExpand,
              curve: FmMotion.noteFieldExpandCurve,
              alignment: Alignment.topCenter,
              child: SizedBox(
                key: const Key('fm-edit-item-note-wrap'),
                width: double.infinity,
                child: _notesExpanded ? _noteField(colors) : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _noteField(FmColorScheme colors) {
    return AnimatedOpacity(
      duration: FmMotion.noteFieldOpacity,
      curve: FmMotion.noteFieldOpacityCurve,
      opacity: 1,
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.surfaceContainer.withValues(alpha: 0.5))),
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        'Notes / Brand Preferences',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedBuilder(
                      animation: _noteController,
                      builder: (BuildContext context, Widget? child) => Text(
                        '${_noteController.text.length}/100',
                        style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 11, color: colors.outline),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    key: const Key('fm-edit-item-note-field'),
                    controller: _noteController,
                    maxLength: 100,
                    maxLines: 2,
                    style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 13, color: colors.onSurface),
                    decoration: InputDecoration(
                      isDense: true,
                      isCollapsed: true,
                      border: InputBorder.none,
                      counterText: '',
                      hintText: 'e.g. Crisp dark leaves, organic only…',
                      hintStyle: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 13, color: colors.outline),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer(FmColorScheme colors) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        border: Border(top: BorderSide(color: colors.surfaceContainer)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Material(
            // Disabled (dimmed, unresponsive) once the name is cleared —
            // the only way out of that state is Delete Item below, not a
            // Save that would otherwise silently keep the old name (found
            // 2026-09-18 QA).
            color: _canSave ? colors.primaryContainer : colors.primaryContainer.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('fm-edit-item-save'),
              borderRadius: BorderRadius.circular(12),
              onTap: _canSave ? _save : null,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                child: Text(
                  'Save Changes',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.onPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('fm-edit-item-delete'),
              borderRadius: BorderRadius.circular(12),
              onTap: _delete,
              child: Container(
                height: 40,
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(Icons.delete_outline, size: 18, color: colors.red),
                    const SizedBox(width: 6),
                    Text(
                      'Delete Item',
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.red,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The category picker opened by `FmEditItemSheet`'s category selector —
/// Stitch's own screen never shows this open state, so the row treatment
/// here is a reasonable, unfussy extension of the design system's existing
/// list-sheet conventions rather than a pixel trace.
class _CategoryPickerSheet extends StatelessWidget {
  const _CategoryPickerSheet({required this.categories, required this.selectedCategoryId});

  final List<FmEditItemCategoryOption> categories;
  final String selectedCategoryId;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(20),
          boxShadow: FmShadow.sheet,
        ),
        child: ListView.builder(
          key: const Key('fm-edit-item-category-picker'),
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: categories.length,
          itemBuilder: (BuildContext context, int index) {
            final FmEditItemCategoryOption option = categories[index];
            final bool selected = option.id == selectedCategoryId;
            return InkWell(
              key: Key('fm-edit-item-category-option-${option.id}'),
              onTap: () => Navigator.of(context).pop(option.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.secondaryFixed.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(option.icon, style: const TextStyle(fontSize: 15)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        option.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 15,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    if (selected) Icon(Icons.check, size: 18, color: colors.primary),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Presents [FmEditItemSheet] via `showModalBottomSheet` directly (a bespoke
/// shell, not `showFmBottomSheet` — this drawer needs its own icon-free
/// title+subtitle+close header and footer actions, not the shared shell's
/// fixed Done-only slot; same reasoning `showFmShareListSheet` already gives
/// for its own sheet). Wraps in `FmAppTheme.of(...)` for the same reason
/// `showFmShareListSheet`/`showFmDestructiveConfirmDialog`/
/// `showFmListOptionsSheet` all do: `showModalBottomSheet`'s route attaches
/// above any page-local `Theme` wrapper, so `context.fmColors` would
/// otherwise fall back to `FmColorScheme.dark()`.
Future<void> showFmEditItemSheet(
  BuildContext context, {
  required String listName,
  required String name,
  required String categoryId,
  required List<FmEditItemCategoryOption> categories,
  required ValueChanged<FmEditItemSheetResult> onDone,
  required VoidCallback onDelete,
  double? quantity,
  String? unit,
  String? note,
}) {
  final Brightness brightness = Theme.of(context).brightness;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => Theme(
      data: FmAppTheme.of(brightness),
      child: FmEditItemSheet(
        listName: listName,
        name: name,
        categoryId: categoryId,
        categories: categories,
        quantity: quantity,
        unit: unit,
        note: note,
        onDone: onDone,
        onDelete: onDelete,
      ),
    ),
  );
}
