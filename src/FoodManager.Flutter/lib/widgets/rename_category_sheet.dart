import 'package:flutter/material.dart';

import '../theme.dart';

/// Bottom sheet for renaming a category — drag handle, backdrop-tap to
/// close (default `showModalBottomSheet` behavior), single pre-filled text
/// field, "Done" commits the trimmed name.
Future<String?> showRenameCategorySheet(BuildContext context, String currentName) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => RenameCategorySheet(currentName: currentName),
  );
}

class RenameCategorySheet extends StatefulWidget {
  const RenameCategorySheet({required this.currentName, super.key});

  final String currentName;

  @override
  State<RenameCategorySheet> createState() => _RenameCategorySheetState();
}

class _RenameCategorySheetState extends State<RenameCategorySheet> {
  late final TextEditingController _nameCtrl = TextEditingController(text: widget.currentName);

  void _done() {
    final String trimmed = _nameCtrl.text.trim();
    Navigator.of(context).pop(trimmed.isEmpty ? widget.currentName : trimmed);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.surfaceCard,
          border: Border(top: BorderSide(color: AppColors.borderStrong)),
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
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
            Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(border: Border.all(color: AppColors.borderStrong), color: AppColors.appBackground),
              child: TextField(
                controller: _nameCtrl,
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
                decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _done(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
