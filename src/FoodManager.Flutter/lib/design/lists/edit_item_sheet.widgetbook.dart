// Widgetbook use-cases for `FmEditItemSheet` (spec 008, FR-007). Only ever
// imported from `lib/widgetbook_main.dart` — the `widgetbook` package must
// never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec (`specs/008-design-system-component-
// library/extractions/EditItemSheet.md`): the default pre-filled state
// (collapsed note), an item that already has a note (still starts
// collapsed — see the spec's §2 flagged quirk), various unit selections,
// the quantity stepper, and both themes via the global `ThemeAddon`. Demo
// data mirrors the prototype's own examples ("Whole milk") plus a
// long-name/long-note item to exercise overflow live (FR-005c
// interactivity).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmEditItemSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Edit "Whole milk" (2 L, note collapsed)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-item sheet ("Whole milk")',
        builder: (BuildContext context) => FmEditItemSheet(
          name: 'Whole milk',
          quantity: 2,
          unit: 'L',
          onDone: (FmEditItemSheetResult r) => debugPrint(
            'done: ${r.name} / ${r.quantity} ${r.unit} / note: ${r.note}',
          ),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Edit an item that already has a note (still starts collapsed)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-item sheet ("Free range eggs")',
        builder: (BuildContext context) => FmEditItemSheet(
          name: 'Free range eggs',
          quantity: 12,
          note: 'Get the ones from the farm stand, not the supermarket',
          onDone: (FmEditItemSheetResult r) => debugPrint(
            'done: ${r.name} / ${r.quantity} ${r.unit} / note: ${r.note}',
          ),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Edit "Sourdough" (no quantity/unit seeded)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-item sheet ("Sourdough")',
        builder: (BuildContext context) => FmEditItemSheet(
          name: 'Sourdough',
          onDone: (FmEditItemSheetResult r) => debugPrint(
            'done: ${r.name} / ${r.quantity} ${r.unit} / note: ${r.note}',
          ),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Long name/note item (overflow check)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-item sheet (long name/note)',
        builder: (BuildContext context) => FmEditItemSheet(
          name:
              'Extra Virgin Cold-Pressed Organic Olive Oil From The Mediterranean Coast',
          quantity: 12345.5,
          unit: 'mL',
          note:
              'Only buy the one from the specific shop near the old train station, not the supermarket brand',
          onDone: (FmEditItemSheetResult r) => debugPrint(
            'done: ${r.name} / ${r.quantity} ${r.unit} / note: ${r.note}',
          ),
        ),
      ),
    ),
  ],
);

/// A button that opens [builder] via `showFmBottomSheet`, so the sheet's
/// real drag-to-dismiss/backdrop-dismiss/Done/stepper/chip/more-options
/// behaviors are all exercisable live in the viewer rather than shown as a
/// static state (FR-005c).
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
