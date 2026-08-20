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

export 'tokens/colors.dart';
export 'tokens/shape.dart';
export 'tokens/spacing.dart';
export 'tokens/typography.dart';

export 'list/category_header.dart';
export 'list/list_row.dart' hide FmRowDragGrip;
export 'list/reorderable_row_list.dart';
