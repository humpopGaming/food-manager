import 'package:flutter/material.dart';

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
  late final TextEditingController _noteCtrl;
  String? _unit;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.item.name);
    _qtyCtrl = TextEditingController(text: widget.item.quantity?.toString() ?? '');
    _noteCtrl = TextEditingController(text: widget.item.note ?? '');
    _unit = widget.item.unit;
  }

  void _bump(double delta) {
    final current = double.tryParse(_qtyCtrl.text) ?? 0;
    final next = (current + delta).clamp(0, double.infinity);
    setState(() => _qtyCtrl.text = next == next.roundToDouble() ? next.toInt().toString() : next.toString());
  }

  void _done() {
    Navigator.of(context).pop(EditItemResult(
      name: _nameCtrl.text.trim().isEmpty ? widget.item.name : _nameCtrl.text.trim(),
      quantity: double.tryParse(_qtyCtrl.text),
      unit: _unit,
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
              margin: const EdgeInsets.only(top: 10, bottom: 4),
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
                child: const Text('Done', style: TextStyle(color: AppColors.accentYellow, fontWeight: FontWeight.bold, fontSize: 15)),
              ),
            ),
            const SizedBox(height: 14),
            _framedField(child: TextField(controller: _nameCtrl, style: _fieldStyle, decoration: _plainDecoration('Item name'))),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _framedField(
                    padding: const EdgeInsets.fromLTRB(12, 5, 12, 0),
                    height: 46,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('QUANTITY', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted, letterSpacing: 0.5)),
                        TextField(
                          controller: _qtyCtrl,
                          keyboardType: TextInputType.number,
                          style: _fieldStyle,
                          decoration: _plainDecoration(null),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _roundButton('-', () => _bump(-1)),
                const SizedBox(width: 10),
                _roundButton('+', () => _bump(1)),
              ],
            ),
            const SizedBox(height: 12),
            _framedField(
              child: Text(
                _unit ?? 'Unit',
                style: _unit == null ? _fieldStyle.copyWith(color: AppColors.textFaint) : _fieldStyle,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: ['L', 'kg', 'mL', 'g'].map((u) {
                final selected = _unit == u;
                return GestureDetector(
                  onTap: () => setState(() => _unit = u),
                  child: Container(
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border.all(color: selected ? AppColors.accentYellow : AppColors.borderStrong),
                      borderRadius: BorderRadius.circular(9999),
                    ),
                    child: Text(u, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: selected ? AppColors.accentYellow : AppColors.textMuted)),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            _framedField(child: TextField(controller: _noteCtrl, style: _fieldStyle, decoration: _plainDecoration('Note'))),
          ],
        ),
      ),
    );
  }

  static const _fieldStyle = TextStyle(color: AppColors.textPrimary, fontSize: 15);

  InputDecoration _plainDecoration(String? hint) => InputDecoration(
        isDense: true,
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

  Widget _roundButton(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.accentYellow, borderRadius: BorderRadius.circular(14)),
        child: Text(label, style: const TextStyle(color: AppColors.onAccentText, fontSize: 20, fontWeight: FontWeight.bold)),
      ),
    );
  }
}
