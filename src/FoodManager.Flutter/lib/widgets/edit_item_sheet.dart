import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/shopping_item.dart';
import '../theme.dart';

/// Bottom sheet mirroring `Popups/EditItemPopup.xaml` — name, quantity +/-,
/// unit chips (L / kg / mL / g), and a note field.
class EditItemResult {
  EditItemResult({required this.name, required this.quantity, required this.unit, required this.note});

  final String name;
  final double? quantity;
  final String? unit;
  final String? note;
}

Future<EditItemResult?> showEditItemSheet(BuildContext context, ShoppingItem item) {
  return showModalBottomSheet<EditItemResult>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => EditItemSheet(item: item),
  );
}

class EditItemSheet extends StatefulWidget {
  const EditItemSheet({required this.item, super.key});

  final ShoppingItem item;

  @override
  State<EditItemSheet> createState() => _EditItemSheetState();
}

class _EditItemSheetState extends State<EditItemSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _noteCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.item.name);
    _qtyCtrl = TextEditingController(text: widget.item.quantity?.toInt().toString() ?? '');
    _unitCtrl = TextEditingController(text: widget.item.unit ?? '');
    _noteCtrl = TextEditingController(text: widget.item.note ?? '');
  }

  void _bump(int delta) {
    final current = int.tryParse(_qtyCtrl.text) ?? 0;
    final next = (current + delta).clamp(0, 999999999);
    setState(() => _qtyCtrl.text = next.toString());
  }

  void _done() {
    Navigator.of(context).pop(EditItemResult(
      name: _nameCtrl.text.trim().isEmpty ? widget.item.name : _nameCtrl.text.trim(),
      quantity: double.tryParse(_qtyCtrl.text),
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
            _framedField(child: TextField(controller: _nameCtrl, style: _fieldStyle, decoration: _plainDecoration('Item name'))),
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
