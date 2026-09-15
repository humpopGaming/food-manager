// App redesign (Stitch, spec 014): the Shopping List screen's "LIST
// OPTIONS" sheet, read from the "Shopping List - Context Menu Open" Stitch
// screen (2026-09-14). Replaces `ShoppingListPage`'s plain-text
// `PopupMenuButton` overflow menu with icon + title + one-line-description
// rows and a separated destructive row — Stitch's own visual language for
// this menu, not present anywhere else in the app yet.
//
// Not to be confused with `pages/list_actions_sheet.dart`'s
// `ListActionsSheet` — that's a different sheet, for a different screen
// (Lists Home's double-tap actions), out of scope for this unit.
library;

import 'package:flutter/material.dart';

import '../overlays/bottom_sheet_shell.dart';
import '../theme.dart';
import '../tokens/colors.dart';
import '../tokens/typography.dart';

/// One row in [FmListOptionsSheet]: an icon, a title, a one-line
/// description, and an optional trailing badge (e.g. "VOICE").
class FmListOptionRow {
  const FmListOptionRow({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    this.badge,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;
  final String? badge;

  /// Red icon/title, no chevron, visually separated below a divider — for
  /// the one terminal, destructive action (Delete List).
  final bool destructive;
}

/// Shows the sheet; pops as soon as a row is tapped, then invokes that
/// row's [FmListOptionRow.onTap] — mirroring `showListActionsSheet`'s
/// pop-then-act pattern so a row's callback can safely push a new route
/// (e.g. Manage Categories) without fighting the sheet's own dismissal.
Future<void> showFmListOptionsSheet(
  BuildContext context, {
  required int itemCount,
  required List<FmListOptionRow> rows,
  FmListOptionRow? destructiveRow,
}) async {
  // Its only caller (`ShoppingListPage`) renders in a local light `Theme`
  // wrapper, but `showFmBottomSheet`'s route attaches to the app-root
  // `Navigator`'s `Overlay`, which sits above that wrapper — so without this
  // explicit `Theme` here, `context.fmColors` inside the sheet fell back to
  // `FmColorScheme.dark()` (T-SL-18's logged gap, STITCH-HANDOVER.md §3).
  final VoidCallback? action = await showFmBottomSheet<VoidCallback>(
    context,
    builder: (_) => Theme(
      data: FmAppTheme.light(),
      child: FmListOptionsSheet(
        itemCount: itemCount,
        rows: rows,
        destructiveRow: destructiveRow,
      ),
    ),
  );
  action?.call();
}

class FmListOptionsSheet extends StatelessWidget {
  const FmListOptionsSheet({
    required this.itemCount,
    required this.rows,
    this.destructiveRow,
    super.key,
  });

  final int itemCount;
  final List<FmListOptionRow> rows;
  final FmListOptionRow? destructiveRow;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return FmBottomSheet(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'LIST OPTIONS',
                  style: FmTypography.settingsEyebrow.copyWith(color: colors.textMuted),
                ),
                Text(
                  '$itemCount ${itemCount == 1 ? 'item' : 'items'}',
                  style: TextStyle(fontSize: 13, color: colors.textFaint),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final FmListOptionRow row in rows) _row(context, row),
            if (destructiveRow != null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Divider(height: 1, color: colors.borderSubtle),
              ),
              _row(context, destructiveRow!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, FmListOptionRow row) {
    final FmColorScheme colors = context.fmColors;
    final Color iconAndTitleColor = row.destructive ? colors.red : colors.textPrimary;
    // STITCH-HANDOVER.md §3: each row's leading icon sits inside its own
    // colored rounded-square badge, not bare.
    final Color badgeBg = row.destructive ? colors.errorContainer.withValues(alpha: 0.5) : colors.surfaceContainer;
    final Color badgeIconColor = row.destructive ? colors.red : colors.primary;
    return InkWell(
      onTap: () => Navigator.of(context).pop(row.onTap),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(row.icon, size: 20, color: badgeIconColor),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        row.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: iconAndTitleColor,
                        ),
                      ),
                      if (row.badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.greenMuted,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            row.badge!,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: colors.green,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    row.description,
                    style: TextStyle(fontSize: 13, color: colors.textMuted),
                  ),
                ],
              ),
            ),
            if (!row.destructive) Icon(Icons.chevron_right, size: 20, color: colors.textFaint),
          ],
        ),
      ),
    );
  }
}
