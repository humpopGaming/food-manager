import 'package:flutter/material.dart';

import '../design/design.dart';

/// Bottom sheet for renaming a category — now a thin wrapper around the
/// design system's [FmEditCategorySheet] (spec 008, `EditCategorySheet.md`),
/// which supplies the shared [FmBottomSheet] shell's drag handle,
/// drag-to-dismiss, backdrop-tap-to-dismiss, and "Done" commit. Returns the
/// trimmed new name when Done commits a non-empty field, or `null` for
/// every other exit (Done on an empty/whitespace-only field — matching the
/// prototype's own `onCatSheetDone` silent no-op, see the extraction spec
/// §5 — backdrop-tap-dismiss, or drag-to-dismiss). Callers (`_rename` in
/// `lib/pages/category_management_page.dart`) already no-op on `null` (and
/// on an unchanged name), so this preserves the pre-existing contract's net
/// behavior without any caller change, even though the ad hoc predecessor
/// returned the unchanged [currentName] instead of `null` in the
/// empty-field case.
Future<String?> showRenameCategorySheet(
    BuildContext context, String currentName) async {
  String? committed;
  await showFmBottomSheet<void>(
    context,
    builder: (_) => FmEditCategorySheet(
      currentName: currentName,
      onDone: (String newName) => committed = newName,
    ),
  );
  return committed;
}
