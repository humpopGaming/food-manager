// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `<!-- EDIT CATEGORY SHEET -->` markup block (lines 427-442) and the
// `openEditCatSheet`/`closeCatSheet`/`onCatSheetBackdropClick`/
// `onCatSheetNameInput`/`onCatSheetDone`/`onCatSheetDrag*` handlers (lines
// 1229-1272). No `.prompt.md` exists for this sheet — the inline
// markup/handlers are the only source, same exception other un-prompt.md'd
// pieces in this library already use. Full extraction at
// `specs/008-design-system-component-library/extractions/
// EditCategorySheet.md`, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - Composes the shared `FmBottomSheet` shell using its **built-in**
//   `onDone`/`doneLabel` slot (unlike `FmListActionsSheet`, which left that
//   slot null because it has two mutually-exclusive panels with different
//   headers) — this sheet has exactly one panel (a single name field) and
//   the shell's fixed Done row is a literal structural match for the
//   prototype's `editDoneTextStyle` Done link, so no custom header is
//   drawn here.
// - `onCatSheetDone`'s commit rule is preserved exactly: the field is
//   trimmed, and a rename is only reported to the caller when the trimmed
//   text is non-empty — an empty/whitespace-only field silently does
//   nothing (no error UI exists in the prototype) but the sheet still
//   closes. There is no duplicate-name check in the prototype either, so
//   none is added here (FR-010 — this piece must not invent new
//   validation).
// - Backdrop-tap-to-dismiss and handle-drag-to-dismiss both come for free
//   from `FmBottomSheet`/`showModalBottomSheet`'s own barrier + drag
//   gesture — neither path ever calls [onDone], matching the prototype's
//   `closeCatSheet()` (used by both) never touching category state,
//   exactly like `onCatSheetDone` is the only path that can commit.
// - No `onChanged` interception of any kind is used (plain
//   `TextEditingController`, no length-based heuristics) — this is the
//   "plain single text field" case flagged in the build-out's known bug
//   class (b) (a paste-vs-typing heuristic that silently destroyed input
//   elsewhere): confirmed inapplicable, see the extraction spec §3.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/typography.dart';
import '../overlays/bottom_sheet_shell.dart';

/// The edit-category sheet (opened via double-tap on an unlocked category
/// row): a single pre-filled name field, committed via the shared
/// [FmBottomSheet]'s "Done" link. See
/// `specs/008-design-system-component-library/extractions/
/// EditCategorySheet.md` for the full anatomy/behavior extraction this
/// implements.
class FmEditCategorySheet extends StatefulWidget {
  const FmEditCategorySheet({
    required this.currentName,
    required this.onDone,
    super.key,
  });

  /// The category's current name, pre-filled into the field.
  final String currentName;

  /// Invoked with the trimmed, non-empty new name when "Done" is tapped
  /// with a non-blank field. **Not** invoked at all if the trimmed field
  /// is empty (matches `onCatSheetDone`'s silent no-op — see the file
  /// header), nor by backdrop-tap or drag-to-dismiss (only "Done" can
  /// commit). The sheet closes itself after calling this.
  final ValueChanged<String> onDone;

  @override
  State<FmEditCategorySheet> createState() => _FmEditCategorySheetState();
}

class _FmEditCategorySheetState extends State<FmEditCategorySheet> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.currentName);

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _commit() {
    final String trimmed = _nameController.text.trim();
    if (trimmed.isNotEmpty) {
      widget.onDone(trimmed);
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return FmBottomSheet(
      key: const Key('fm-edit-category-sheet'),
      onDone: _commit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            border: Border.all(color: colors.border),
            color: colors.canvas,
            borderRadius: BorderRadius.circular(6),
          ),
          child: TextField(
            key: const Key('fm-edit-category-name-field'),
            controller: _nameController,
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 15,
              color: colors.textHi,
            ),
            decoration: InputDecoration(
              isDense: true,
              isCollapsed: true,
              border: InputBorder.none,
              hintText: 'Category name',
              hintStyle: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 15,
                color: colors.textFaint,
              ),
            ),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _commit(),
          ),
        ),
      ),
    );
  }
}
