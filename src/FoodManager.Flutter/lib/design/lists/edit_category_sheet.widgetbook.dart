// Widgetbook use-cases for `FmEditCategorySheet` (spec 008, FR-007). Only
// ever imported from `lib/widgetbook_main.dart` — the `widgetbook` package
// must never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec (`specs/008-design-system-component-
// library/extractions/EditCategorySheet.md`): the default pre-filled state,
// Done committing a rename, and both themes via the global `ThemeAddon`.
// Demo data mirrors realistic category names from the prototype's own
// examples ("Dairy"), plus a long name to exercise the field's overflow
// handling live (FR-005c interactivity).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmEditCategorySheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Edit "Dairy" (Done commits the trimmed name)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-category sheet ("Dairy")',
        builder: (BuildContext context) => FmEditCategorySheet(
          currentName: 'Dairy',
          onDone: (String name) => debugPrint('renamed to: $name'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Edit a long category name (overflow check)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-category sheet (long name)',
        builder: (BuildContext context) => FmEditCategorySheet(
          currentName:
              'Fruit, Vegetables & Fresh Produce (Extra Long Category Name)',
          onDone: (String name) => debugPrint('renamed to: $name'),
        ),
      ),
    ),
  ],
);

/// A button that opens [builder] via `showFmBottomSheet`, so the sheet's
/// real drag-to-dismiss/backdrop-dismiss/Done behaviors are all exercisable
/// live in the viewer rather than shown as a static state (FR-005c).
class _OpenSheetDemo extends StatelessWidget {
  const _OpenSheetDemo({required this.buttonLabel, required this.builder});

  final String buttonLabel;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton(
        onPressed: () => showFmBottomSheet<void>(context, builder: builder),
        child: Text(buttonLabel, textAlign: TextAlign.center),
      ),
    );
  }
}
