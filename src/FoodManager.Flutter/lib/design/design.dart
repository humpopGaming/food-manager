/// Food Manager design system library (spec 008). Pages must import visual
/// primitives only from this barrel, never token or component files
/// directly, once the library covers everything they need.
///
/// Status: partial — `lists/ItemRow` (full public contract per the design
/// project, `checked`/`name`/`note`/`qty`/`size`/`onToggle`, plus
/// same-category drag-to-reorder support sourced from the live
/// prototype's drag engine — no `locked`, see item_row.dart's header for
/// why) and `FmCategoryHeader` (derived from the prototype, not backed by
/// a `.prompt.md` — flagged for confirmation, see category_header.dart's
/// header). Not yet consumed by `lib/pages/`.
library;

export 'tokens/colors.dart';
export 'tokens/shape.dart';
export 'tokens/spacing.dart';
export 'tokens/typography.dart';
export 'theme.dart';

export 'core/chip.dart';
export 'feedback/toast.dart';
export 'list/category_header.dart';
export 'list/item_row.dart' hide ItemRowDragGrip;
export 'lists/add_category_bar.dart';
export 'lists/add_item_bar.dart';
export 'lists/add_list_bar.dart';
export 'lists/all_done_notice.dart';
export 'lists/category_row.dart';
export 'lists/checked_items_section.dart';
export 'lists/collaborators_sheet.dart';
export 'lists/edit_category_sheet.dart';
export 'lists/edit_item_sheet.dart';
export 'lists/join_shared_list_sheet.dart';
export 'lists/list_actions_sheet.dart';
export 'lists/list_row.dart';
export 'lists/lists_home_empty_state.dart';
export 'lists/share_list_sheet.dart';
export 'lists/shopping_empty_state.dart';
export 'lists/shopping_progress_bar.dart';
export 'nav/top_nav_bar.dart';
export 'overlays/bottom_sheet_shell.dart';
export 'overlays/confirm_dialog.dart';
export 'settings/settings_group.dart';
export 'settings/settings_option_picker_sheet.dart';
export 'settings/settings_row.dart';
export 'settings/voice_assistance_sheet.dart';
export 'settings/voice_assistant_detail.dart';
