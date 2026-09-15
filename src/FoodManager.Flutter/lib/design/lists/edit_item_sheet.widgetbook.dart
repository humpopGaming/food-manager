// Widgetbook use-cases for `FmEditItemSheet` (STITCH-HANDOVER.md §7/§8).
// Only ever imported from `lib/widgetbook_main.dart` — the `widgetbook`
// package must never leak into the production entrypoint (SC-004).
//
// Covers: the default pre-filled state (collapsed note), the category
// selector, the quantity stepper, unit chips (including a seeded custom
// unit), and the Save Changes / Delete Item footer actions. Demo data
// mirrors the Stitch screen's own examples ("Organic Tuscan Kale") plus a
// long-name/long-note item to exercise overflow live.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

const List<FmEditItemCategoryOption> _demoCategories = <FmEditItemCategoryOption>[
  FmEditItemCategoryOption(id: 'produce', name: 'Fresh Produce & Herbs', icon: '🥬'),
  FmEditItemCategoryOption(id: 'dairy', name: 'Dairy, Bakery & Deli', icon: '🧀'),
  FmEditItemCategoryOption(id: 'pantry', name: 'Pantry & Essentials', icon: '🫙'),
];

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmEditItemSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Edit "Organic Tuscan Kale" (1 bunch, note collapsed)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-item drawer ("Organic Tuscan Kale")',
        builder: (BuildContext context) => FmEditItemSheet(
          listName: 'Weekly Essentials',
          name: 'Organic Tuscan Kale',
          categoryId: 'produce',
          categories: _demoCategories,
          quantity: 1,
          note: 'crisp dark leaves',
          onDone: (FmEditItemSheetResult r) => debugPrint(
            'done: ${r.name} / ${r.categoryId} / ${r.quantity} ${r.unit} / note: ${r.note}',
          ),
          onDelete: () => debugPrint('delete tapped'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Edit "Greek Whole Milk Yogurt" (custom unit "32 oz")',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-item drawer ("Greek Whole Milk Yogurt")',
        builder: (BuildContext context) => FmEditItemSheet(
          listName: 'Weekly Essentials',
          name: 'Greek Whole Milk Yogurt',
          categoryId: 'dairy',
          categories: _demoCategories,
          quantity: 1,
          unit: 'oz',
          onDone: (FmEditItemSheetResult r) => debugPrint(
            'done: ${r.name} / ${r.categoryId} / ${r.quantity} ${r.unit} / note: ${r.note}',
          ),
          onDelete: () => debugPrint('delete tapped'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Edit "Sourdough" (no quantity/unit seeded)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-item drawer ("Sourdough")',
        builder: (BuildContext context) => FmEditItemSheet(
          listName: 'Weekly Essentials',
          name: 'Sourdough',
          categoryId: 'pantry',
          categories: _demoCategories,
          onDone: (FmEditItemSheetResult r) => debugPrint(
            'done: ${r.name} / ${r.categoryId} / ${r.quantity} ${r.unit} / note: ${r.note}',
          ),
          onDelete: () => debugPrint('delete tapped'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Long name/note item (overflow check)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-item drawer (long name/note)',
        builder: (BuildContext context) => FmEditItemSheet(
          listName: 'Weekly Essentials & Groceries For The Whole Household',
          name: 'Extra Virgin Cold-Pressed Organic Olive Oil From The Mediterranean Coast',
          categoryId: 'pantry',
          categories: _demoCategories,
          quantity: 12345,
          unit: 'mL',
          note: 'Only buy the one from the specific shop near the old train station, not the supermarket brand',
          onDone: (FmEditItemSheetResult r) => debugPrint(
            'done: ${r.name} / ${r.categoryId} / ${r.quantity} ${r.unit} / note: ${r.note}',
          ),
          onDelete: () => debugPrint('delete tapped'),
        ),
      ),
    ),
  ],
);

/// A button that opens [builder] via `showModalBottomSheet` directly
/// (mirroring `showFmEditItemSheet`'s own bespoke shell — see that
/// function's doc comment for why this drawer doesn't use
/// `showFmBottomSheet`), so the sheet's real drag/backdrop-dismiss/Save/
/// Delete/stepper/chip/category-picker/more-options behaviors are all
/// exercisable live in the viewer rather than shown as a static state.
class _OpenSheetDemo extends StatelessWidget {
  const _OpenSheetDemo({required this.buttonLabel, required this.builder});

  final String buttonLabel;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          backgroundColor: Colors.transparent,
          isScrollControlled: true,
          builder: builder,
        ),
        child: Text(buttonLabel, textAlign: TextAlign.center),
      ),
    );
  }
}
