/// Food Manager design system library (spec 008). Pages must import visual
/// primitives only from this barrel, never token or component files
/// directly, once the library covers everything they need.
///
/// Status: `FmListRow` (spec 010-unify-list-row-component's generalisation
/// of the former `FmItemRow` — deliberately merges the design project's
/// separate `lists/ItemRow` and `lists/CategoryRow` entries into one
/// component per that spec's FR-010, see list_row.dart's header),
/// `FmReorderableRowList` (the long-press+pan reorder engine replacing
/// `ReorderableListView`), and `FmCategoryHeader` (derived from the
/// prototype, not backed by a `.prompt.md` — flagged for confirmation, see
/// category_header.dart's header) are now consumed by both
/// `ShoppingListPage` and `CategoryManagementPage` in `lib/pages/`.
library;

export 'tokens/category_swatches.dart';
export 'tokens/colors.dart';
export 'tokens/list_swatches.dart';
export 'tokens/shape.dart';
export 'tokens/spacing.dart';
export 'tokens/typography.dart';
export 'theme.dart';

export 'core/chip.dart';
export 'feedback/toast.dart';
export 'feedback/hold_radiate.dart';
export 'feedback/tip_banner.dart';
export 'list/category_header.dart';
export 'density_scope.dart';
export 'list/list_row.dart' hide FmRowDragGrip;
export 'list/reorderable_row_list.dart';
export 'lists/add_category_bar.dart';
export 'lists/add_item_bar.dart';
export 'lists/add_list_bar.dart';
export 'lists/all_done_notice.dart';
export 'lists/category_filter.dart';
export 'lists/category_filter_chips.dart';
export 'lists/checked_items_section.dart';
export 'lists/collaborators_sheet.dart';
export 'lists/customize_category_sheet.dart';
export 'lists/edit_item_sheet.dart';
export 'lists/edit_list_sheet.dart';
export 'lists/list_badge.dart';
export 'lists/join_shared_list_sheet.dart';
export 'lists/list_options_sheet.dart';
export 'lists/lists_home_empty_state.dart';
export 'lists/share_list_sheet.dart';
export 'lists/shopping_empty_state.dart';
export 'recipes/recipe_filter_chips.dart';
export 'lists/shopping_progress_bar.dart';
export 'nav/sub_page_header.dart';
export 'nav/top_nav_bar.dart';
export 'overlays/bottom_sheet_shell.dart';
export 'overlays/confirm_dialog.dart';
export 'overlays/destructive_confirm_dialog.dart';
export 'overlays/shared_list_dialogs.dart';
export 'premium/ad_slot.dart';
export 'premium/house_ad_banner.dart';
export 'premium/phone_frame.dart';
