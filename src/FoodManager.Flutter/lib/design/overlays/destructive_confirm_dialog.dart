// App redesign (Stitch, spec 014): the centered destructive-confirmation
// card, read from the "Delete List Confirmation - Sprout Market" Stitch
// screen (2026-09-14) — a red icon in a circular wash, title, subtitle,
// filled crimson action button, then a neutral soft-pill cancel button
// below it. Replaces the plain `AlertDialog` previously used for deleting a
// list. No confirmation checkbox — Stitch's own AI-chat history for this
// screen records that checkbox being deliberately removed before this spec
// existed; not re-added here.
//
// Generic (not list-specific) since Stitch's revision history for this one
// screen already anticipates the same pattern recurring elsewhere
// (deleting a category, removing a collaborator) — the props are the only
// per-caller thing, not a new card built per caller.
//
// Scrim: `showDialog`'s default `barrierColor` (`Colors.black54`) is left
// untouched here, matching `showFmBottomSheet`'s own default scrim (the
// "Share List Sheet" standard referenced in Stitch's chat) — both already
// use the same Material default, so no override was needed.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../theme.dart';

/// Shows the card via `showDialog` and returns true if the destructive
/// action was confirmed (false/null on cancel or dismiss).
///
/// Its only caller (`ShoppingListPage`) renders in a local `Theme` wrapper,
/// but `showDialog`'s route attaches to the app-root `Navigator`'s
/// `Overlay`, which sits above that wrapper — so without this explicit
/// `Theme` here, `context.fmColors` inside the dialog fell back to
/// `FmColorScheme.dark()` (T-SL-18's logged gap, STITCH-HANDOVER.md §3/§4).
/// Resolved against the ambient `Theme.of(context)`'s brightness (dark-mode
/// follow-up, 2026-09-18) so this dialog follows the same light/dark
/// resolution as the rest of the app instead of hardcoding light.
Future<bool?> showFmDestructiveConfirmDialog(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  IconData confirmIcon = Icons.delete_outline,
}) {
  final Brightness brightness = Theme.of(context).brightness;
  return showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => Theme(
      data: FmAppTheme.of(brightness),
      child: FmDestructiveConfirmDialog(
        icon: icon,
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        confirmIcon: confirmIcon,
      ),
    ),
  );
}

class FmDestructiveConfirmDialog extends StatelessWidget {
  const FmDestructiveConfirmDialog({
    required this.icon,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.cancelLabel = 'Cancel',
    this.confirmIcon = Icons.delete_outline,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final IconData confirmIcon;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Dialog(
      backgroundColor: colors.surfaceCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: colors.errorContainer, shape: BoxShape.circle),
              child: Icon(icon, color: colors.red, size: 26),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: colors.textPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colors.textMuted, height: 1.4),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.red,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(confirmIcon, size: 18, color: Colors.white),
                    const SizedBox(width: 8),
                    Text(confirmLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                style: TextButton.styleFrom(
                  backgroundColor: colors.canvasAlt,
                  foregroundColor: colors.textPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(cancelLabel, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
