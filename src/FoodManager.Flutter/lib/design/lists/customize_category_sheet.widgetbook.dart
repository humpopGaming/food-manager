// Widgetbook use-cases for `FmCustomizeCategorySheet`
// (STITCH-HANDOVER.md §11/§12). Only ever imported from
// `lib/widgetbook_main.dart` — the `widgetbook` package must never leak into
// the production entrypoint (SC-004).
//
// Covers: the default pre-filled state (with a pre-selected icon/color),
// Save committing the result, Delete invoking its own callback, and both
// themes via the global `ThemeAddon`.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmCustomizeCategorySheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Customize "Produce" (no prior icon/color)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open customize-category sheet ("Produce")',
        currentName: 'Produce',
        currentIcon: null,
        currentColor: null,
      ),
    ),
    WidgetbookUseCase(
      name: 'Customize "Dairy" (already customized)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open customize-category sheet ("Dairy")',
        currentName: 'Dairy',
        currentIcon: '🧀',
        currentColor: 'sky-blue',
      ),
    ),
  ],
);

/// A button that opens the sheet via `showFmCustomizeCategorySheet`, so its
/// real swatch/icon-grid/search-filter interactions are all exercisable
/// live in the viewer rather than shown as a static state.
class _OpenSheetDemo extends StatelessWidget {
  const _OpenSheetDemo({
    required this.buttonLabel,
    required this.currentName,
    required this.currentIcon,
    required this.currentColor,
  });

  final String buttonLabel;
  final String currentName;
  final String? currentIcon;
  final String? currentColor;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton(
        onPressed: () => showFmCustomizeCategorySheet(
          context,
          currentName: currentName,
          currentIcon: currentIcon,
          currentColor: currentColor,
          onSave: (FmCustomizeCategoryResult r) =>
              debugPrint('saved: ${r.name} / ${r.icon} / ${r.color}'),
          onDelete: () => debugPrint('deleted'),
        ),
        child: Text(buttonLabel, textAlign: TextAlign.center),
      ),
    );
  }
}
