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

export 'list/category_header.dart';
export 'list/item_row.dart' hide ItemRowDragGrip;
