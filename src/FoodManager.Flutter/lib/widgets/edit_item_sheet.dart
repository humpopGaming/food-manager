import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/shopping_item.dart';

/// Opens the design-system `FmEditItemSheet`, seeded from [item], and
/// returns the committed [EditItemResult] (or `null` if dismissed without
/// committing). Public contract (`EditItemResult`/`showEditItemSheet`)
/// unchanged from the pre-migration ad hoc implementation this replaces —
/// `lib/pages/shopping_list_page.dart`'s `_handleNameDoubleTap` consumes
/// this exact signature and needed no changes (FR-010: existing service
/// calls/validation preserved 100%, only the sheet's internal rendering
/// moved to `FmEditItemSheet`, `lib/design/lists/edit_item_sheet.dart`).
///
/// See `specs/008-design-system-component-library/extractions/
/// EditItemSheet.md` for the full anatomy/behavior extraction this now
/// renders.
class EditItemResult {
  EditItemResult({required this.name, required this.quantity, required this.unit, required this.note});

  final String name;
  final double? quantity;
  final String? unit;
  final String? note;
}

Future<EditItemResult?> showEditItemSheet(BuildContext context, ShoppingItem item) async {
  // `FmEditItemSheet` owns its own single `Navigator.maybePop()` call on
  // commit (see its `_commit()`), so this wrapper doesn't also pop with a
  // value — that would race a second pop against the sheet's own. Instead
  // `onDone` just captures the result into this closure; if the sheet is
  // dismissed via backdrop-tap or drag-to-dismiss instead of Done, `onDone`
  // is never invoked and this stays `null`, matching the original
  // `showModalBottomSheet<EditItemResult?>` contract.
  EditItemResult? committed;
  await showFmBottomSheet<void>(
    context,
    builder: (BuildContext context) => FmEditItemSheet(
      name: item.name,
      quantity: item.quantity,
      unit: item.unit,
      note: item.note,
      onDone: (FmEditItemSheetResult result) {
        committed = EditItemResult(
          name: result.name,
          quantity: result.quantity,
          unit: result.unit,
          note: result.note,
        );
      },
    ),
  );
  return committed;
}
