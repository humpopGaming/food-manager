import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/category.dart';
import '../models/shopping_item.dart';
import '../theme.dart';

/// Bottom sheet mirroring `Popups/EditItemPopup.xaml` — a category dropdown
/// + name field on one row (spec 015 US2), quantity +/-, unit chips
/// (L / kg / mL / g), and a note field.
class EditItemResult {
  EditItemResult({
    required this.name,
    required this.categoryId,
    required this.quantity,
    required this.unit,
    required this.note,
  });

  final String name;

  /// The category selected in the dropdown — unchanged from the item's
  /// original category if the user never touched the dropdown.
  final String categoryId;
  final double? quantity;
  final String? unit;
  final String? note;
}

/// [categories] MUST include the item's own current category (every global
/// category is already on every list — spec 015 research.md §2) — listing
/// every existing category is what lets the user move an item into a
/// category that currently has no items on this list.
Future<EditItemResult?> showEditItemSheet(
  BuildContext context,
  ShoppingItem item, {
  required List<Category> categories,
}) {
  return showModalBottomSheet<EditItemResult>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => EditItemSheet(item: item, categories: categories),
  );
}

class EditItemSheet extends StatefulWidget {
  const EditItemSheet({required this.item, required this.categories, super.key});

  final ShoppingItem item;
  final List<Category> categories;

  @override
  State<EditItemSheet> createState() => _EditItemSheetState();
}

class _EditItemSheetState extends State<EditItemSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _noteCtrl;
  late String _selectedCategoryId;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.item.name);
    _qtyCtrl = TextEditingController(text: widget.item.quantity?.toInt().toString() ?? '');
    _unitCtrl = TextEditingController(text: widget.item.unit ?? '');
    _noteCtrl = TextEditingController(text: widget.item.note ?? '');
    _selectedCategoryId = widget.item.categoryId;
  }

  // Floored at 1, not 0 (pre-landing review, spec 015 US3): the add bar
  // guarantees every item's quantity is a whole number >= 1 — this sheet's
  // own stepper must not be able to undo that once a user edits the item.
  void _bump(int delta) {
    final current = int.tryParse(_qtyCtrl.text) ?? 1;
    final next = (current + delta).clamp(1, 999999999);
    setState(() => _qtyCtrl.text = next.toString());
  }

  void _done() {
    final double? typedQuantity = double.tryParse(_qtyCtrl.text);
    Navigator.of(context).pop(EditItemResult(
      name: _nameCtrl.text.trim().isEmpty ? widget.item.name : _nameCtrl.text.trim(),
      categoryId: _selectedCategoryId,
      // Coerce to >= 1 rather than passing through a cleared/invalid field
      // as null — matches the add bar's "always >= 1, always shown" floor
      // (pre-landing review, spec 015 US3) so clearing this field can't
      // silently drop the item's quantity display.
      quantity: (typedQuantity == null || typedQuantity < 1) ? 1 : typedQuantity,
      unit: _unitCtrl.text.trim().isEmpty ? null : _unitCtrl.text.trim(),
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceCard,
          border: const Border(top: BorderSide(color: AppColors.borderStrong)),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), offset: const Offset(0, -18), blurRadius: 40)],
        ),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10),
              alignment: Alignment.center,
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: AppColors.gray300, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _done,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.only(top: 4, bottom: 14),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: Colors.transparent,
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 15, letterSpacing: 0),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _categoryDropdown(),
                const SizedBox(width: 8),
                Expanded(
                  child: _framedField(
                    child: TextField(controller: _nameCtrl, style: _fieldStyle, decoration: _plainDecoration('Item name')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _fieldBox(
                    label: 'QUANTITY',
                    child: TextField(
                      controller: _qtyCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: _fieldStyle,
                      decoration: _plainDecoration(null, isCollapsed: true),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _fieldBox(
                    label: 'UNIT',
                    child: TextField(
                      controller: _unitCtrl,
                      inputFormatters: [LengthLimitingTextInputFormatter(10)],
                      style: _fieldStyle,
                      decoration: _plainDecoration(null, isCollapsed: true),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _roundButton('-', () => _bump(-1)),
                const SizedBox(width: 10),
                _roundButton('+', () => _bump(1)),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: ['L', 'kg', 'mL', 'g'].map((u) {
                return GestureDetector(
                  onTap: () => setState(() => _unitCtrl.text = u),
                  child: IntrinsicWidth(
                    child: Container(
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.borderStrong),
                        borderRadius: BorderRadius.circular(9999),
                      ),
                      child: Text(u, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textMuted)),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            _framedField(child: TextField(controller: _noteCtrl, style: _fieldStyle, decoration: _plainDecoration('Notes'))),
          ],
        ),
      ),
    );
  }

  /// The dropdown immediately before the name field (spec 015 US2): lists
  /// every existing category — no "create new category" option, that stays
  /// in Manage Categories — and pre-selects the item's current one.
  ///
  /// Built on `PopupMenuButton` rather than `DropdownButton`: the latter's
  /// closed-state display defaults to a FIXED `itemHeight`
  /// (`kMinInteractiveDimension`, 48px) that does not scale with text size,
  /// so its selected-item text genuinely overflows that fixed box at large
  /// system font scales (`RenderFlex overflowed ... on the bottom`,
  /// independent of surrounding layout/viewport — confirmed by reproducing
  /// with `itemHeight: null`, which fixes the open menu's rows but not the
  /// closed display). `PopupMenuButton`'s closed-state child is plain
  /// content this widget fully controls, with no such fixed-height default,
  /// so it grows correctly with text scale. A fixed max width + the
  /// `Expanded` name-field neighbour keep this row horizontally overflow
  /// -safe; the selected label ellipsizes rather than wraps, since this is
  /// a single-line row.
  Widget _categoryDropdown() {
    final Category? selected = widget.categories
        .cast<Category?>()
        .firstWhere((Category? c) => c?.id == _selectedCategoryId, orElse: () => null);
    return PopupMenuButton<String>(
      key: const Key('edit-item-category-dropdown'),
      color: AppColors.surfaceCard,
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      onSelected: (String value) => setState(() => _selectedCategoryId = value),
      itemBuilder: (BuildContext context) => widget.categories
          .map(
            (Category c) => PopupMenuItem<String>(
              value: c.id,
              child: Text(c.name, overflow: TextOverflow.ellipsis, maxLines: 1),
            ),
          )
          .toList(),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 130, minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.borderStrong),
          color: AppColors.appBackground,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: Text(
                selected?.name ?? '',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
            const Icon(Icons.arrow_drop_down, color: AppColors.textFaint, size: 18),
          ],
        ),
      ),
    );
  }

  static const _fieldStyle = TextStyle(color: Colors.white, fontSize: 15);

  InputDecoration _plainDecoration(String? hint, {bool isCollapsed = false}) => InputDecoration(
        isDense: true,
        isCollapsed: isCollapsed,
        border: InputBorder.none,
        hintText: hint,
        hintStyle: const TextStyle(color: AppColors.textFaint),
      );

  Widget _framedField({required Widget child, EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 14), double height = 46}) {
    return Container(
      height: height,
      padding: padding,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.borderStrong),
        color: AppColors.appBackground,
        borderRadius: BorderRadius.circular(6),
      ),
      child: child,
    );
  }

  Widget _fieldBox({required String label, required Widget child}) {
    return _framedField(
      padding: const EdgeInsets.fromLTRB(12, 5, 12, 0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted, letterSpacing: 0.5)),
          child,
        ],
      ),
    );
  }

  Widget _roundButton(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(14)),
        child: Text(label, style: const TextStyle(color: AppColors.onAccentText, fontSize: 20, fontWeight: FontWeight.bold)),
      ),
    );
  }
}
