import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/list_repository.dart' show DuplicateListMode;

/// Mode picker shown from "Duplicate list" on the list actions sheet
/// (Acceptance Scenario 1): a back arrow returns to Lists Home without
/// duplicating anything, otherwise each row immediately duplicates and
/// closes.
Future<DuplicateListMode?> showDuplicateListSheet(BuildContext context) {
  // The sheet's route attaches to the root Navigator, outside any page's local `Theme`, so wrap
  // it explicitly (same pitfall documented on `destructive_confirm_dialog.dart`).
  final Brightness brightness = Theme.of(context).brightness;
  return showFmBottomSheet<DuplicateListMode>(
    context,
    builder: (_) => Theme(data: FmAppTheme.of(brightness), child: const DuplicateListSheet()),
  );
}

class DuplicateListSheet extends StatelessWidget {
  const DuplicateListSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return FmBottomSheet(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                IconButton(
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.arrow_back, color: colors.onSurface),
                ),
                Expanded(
                  child: Text(
                    'Duplicate list',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.onSurface, fontSize: 17, fontWeight: FontWeight.w700),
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
    final FmColorScheme colors = context.fmColors;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          border: showBottomBorder ? Border(bottom: BorderSide(color: colors.border)) : null,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: TextStyle(color: colors.onSurface, fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            Icon(Icons.chevron_right, size: 20, color: colors.textFaint),
          ],
        ),
      ),
    );
  }
}
