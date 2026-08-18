// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `CONFIRM DELETE LIST` (lines 513-525), `CONFIRM LEAVE LIST` (527-539),
// and `CONFIRM REMOVE PERSON` (721-733) blocks and their
// `confirmDeleteList`/`confirmLeaveList`/`confirmRemovePerson`/
// `showToast`/`handleToast` handlers. No `components/overlays/` `.prompt.md`
// exists for this element (not in the design project's component
// inventory) — extracted directly from the prototype per spec.md FR-005's
// fallback. Full extraction at
// `specs/008-design-system-component-library/extractions/
// ConfirmDialogs.md`, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - All three prototype confirm dialogs (delete list, leave list, remove
//   person) are byte-identical in styling, differing only in copy — so
//   this is one generic, parameterized `FmConfirmDialog` rather than three
//   hardcoded widgets (extraction spec §1).
// - The card's `border-radius:14px` and its buttons' `border-radius:8px`
//   are two distinct new tokens (`FmRadius.dialog`/`FmRadius.dialogButton`)
//   — `tokens/spacing.css`'s `--fm-radius-md` comment ("confirm dialogs...")
//   is flagged as likely mislabeling the *button* radius as the card's;
//   see extraction spec §1 and `tokens/shape.dart`.
// - No non-danger variant: every confirm dialog the prototype actually
//   shows (delete, leave, remove person) uses the red confirm button, and
//   there is no real call site for anything else — a `danger: false`
//   branch was cut per the project constitution's YAGNI rule (2026-08-15
//   critic review) rather than kept as speculative, unsourced surface
//   area. Add it back only against an actual non-destructive confirm
//   dialog the app needs, not a hypothetical one.
// - No custom open/close motion: the prototype defines none for these
//   dialogs (unlike toasts/sheets, which have explicit CSS
//   transitions/keyframes), so Flutter's default `showDialog`
//   fade-transition is used as-is.
// - `onConfirm` is a plain synchronous `VoidCallback`, invoked before the
//   dialog pops itself — the caller performs the actual delete/leave/
//   remove call *after* `showFmConfirmDialog` resolves `true`, exactly
//   mirroring the pre-existing `lib/pages/list_actions_sheet.dart` and
//   `lib/pages/shopping_list_page.dart` call sites' own
//   `await showDialog<bool>(...); if (confirmed == true) { await
//   delete(); }` pattern. This is deliberately also the composition point
//   for triggering the not-yet-built `feedback/Toast` (e.g. the delete
//   -with-undo-toast flow) — see extraction spec §7. `FmConfirmDialog`
//   itself knows nothing about toasts.
// - Buttons are visually 44dp tall (exact prototype value) but each gets a
//   48dp minimum hit area per spec.md's Edge Cases (mandated translation,
//   not a deviation) via an outer 48dp-tall tap target centered on the
//   44dp visual button.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

/// Generic reusable confirm dialog — "delete list" / "leave list" /
/// "remove person" (and any future destructive-or-not confirmation) are all
/// this same visual shape with different copy, per the design source (see
/// file header). Present it via [showFmConfirmDialog] rather than
/// constructing this widget directly with `showDialog`, unless you need
/// the raw widget (e.g. in a Widgetbook use-case or a test).
class FmConfirmDialog extends StatelessWidget {
  const FmConfirmDialog({
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.onConfirm,
    this.cancelLabel = 'Cancel',
    this.onCancel,
    super.key,
  });

  final String title;
  final String body;
  final String confirmLabel;
  final String cancelLabel;

  /// Invoked when the confirm button is tapped, before the dialog pops
  /// itself. See file header — this is the composition point for a
  /// caller-owned toast (e.g. delete-with-undo).
  final VoidCallback onConfirm;

  /// Invoked when the cancel button is tapped. Defaults to
  /// `Navigator.of(context).maybePop(false)` when left null, matching
  /// [showFmConfirmDialog]'s own cancel wiring.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Container(
          key: const Key('fm-confirm-dialog'),
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
          decoration: BoxDecoration(
            color: colors.surfaceCard,
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(FmRadius.dialog),
            boxShadow: FmShadow.dialog,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colors.textHi,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 14,
                  height: 1.5,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _DialogButton(
                      key: const Key('fm-confirm-dialog-cancel'),
                      label: cancelLabel,
                      textColor: colors.textPrimary,
                      onTap: onCancel ??
                          () => Navigator.of(context).maybePop(false),
                      background: Colors.transparent,
                      borderColor: colors.border,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _DialogButton(
                      key: const Key('fm-confirm-dialog-confirm'),
                      label: confirmLabel,
                      textColor: colors.textHi,
                      onTap: onConfirm,
                      background: colors.red,
                      borderColor: null,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Presents [FmConfirmDialog] via `showDialog`, wiring confirm/cancel to
/// resolve the returned future (`true` on confirm, `false` on cancel or
/// backdrop tap) — the near drop-in replacement for the ad hoc
/// `showDialog<bool>(... AlertDialog ...)` call sites this migrates.
Future<bool> showFmConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    barrierColor: FmShadow.dialogBarrier,
    builder: (BuildContext dialogContext) => FmConfirmDialog(
      title: title,
      body: body,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      onConfirm: () => Navigator.of(dialogContext).pop(true),
      onCancel: () => Navigator.of(dialogContext).pop(false),
    ),
  );
  return result ?? false;
}

/// A confirm-dialog button: 44dp visual height (exact prototype value)
/// inside a 48dp tap target (spec.md Edge Cases' mandated touch-target
/// translation).
class _DialogButton extends StatelessWidget {
  const _DialogButton({
    required this.label,
    required this.textColor,
    required this.onTap,
    required this.background,
    required this.borderColor,
    required this.fontWeight,
    super.key,
  });

  final String label;
  final Color textColor;
  final VoidCallback onTap;
  final Color background;
  final Color? borderColor;
  final FontWeight fontWeight;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(FmRadius.dialogButton),
          child: Center(
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                border: borderColor != null
                    ? Border.all(color: borderColor!)
                    : null,
                borderRadius: BorderRadius.circular(FmRadius.dialogButton),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 14,
                  fontWeight: fontWeight,
                  color: textColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
