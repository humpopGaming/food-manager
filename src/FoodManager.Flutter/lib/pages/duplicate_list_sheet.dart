import 'package:flutter/material.dart';

import '../services/list_repository.dart' show DuplicateListMode;
import '../theme.dart';

/// Mode picker shown from "Duplicate list" on the list actions sheet
/// (Acceptance Scenario 1): a back arrow returns to Lists Home without
/// duplicating anything, otherwise each row immediately duplicates and
/// closes.
Future<DuplicateListMode?> showDuplicateListSheet(BuildContext context) {
  return showModalBottomSheet<DuplicateListMode>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => const DuplicateListSheet(),
  );
}

class DuplicateListSheet extends StatelessWidget {
  const DuplicateListSheet({super.key});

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
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 28),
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
            Row(
              children: <Widget>[
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
                ),
                const Expanded(
                  child: Text(
                    'Duplicate list',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 48),
              ],
            ),
            const SizedBox(height: 8),
            _ModeRow(
              label: 'Whole list',
              onTap: () => Navigator.of(context).pop(DuplicateListMode.whole),
            ),
            _ModeRow(
              label: 'Unpurchased items',
              onTap: () => Navigator.of(context).pop(DuplicateListMode.unpurchased),
            ),
            _ModeRow(
              label: 'Purchased items',
              onTap: () => Navigator.of(context).pop(DuplicateListMode.purchased),
            ),
            _ModeRow(
              label: 'Empty list',
              onTap: () => Navigator.of(context).pop(DuplicateListMode.empty),
              showBottomBorder: false,
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeRow extends StatelessWidget {
  const _ModeRow({required this.label, required this.onTap, this.showBottomBorder = true});

  final String label;
  final VoidCallback onTap;
  final bool showBottomBorder;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          border: showBottomBorder ? const Border(bottom: BorderSide(color: AppColors.borderStrong)) : null,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ),
            const Icon(Icons.chevron_right, size: 20, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
