// Widgetbook use-cases for `FmChip` (spec 008, FR-007). Only ever imported
// from `lib/widgetbook_main.dart` — the `widgetbook` package must never
// leak into the production entrypoint (SC-004).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmChip',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Unselected',
      builder: (BuildContext context) => Center(
        child: FmChip(label: 'kg', selected: false, onTap: () {}),
      ),
    ),
    WidgetbookUseCase(
      name: 'Selected',
      builder: (BuildContext context) => Center(
        child: FmChip(label: 'kg', selected: true, onTap: () {}),
      ),
    ),
    WidgetbookUseCase(
      name: 'Unit row (interactive — tap to select)',
      builder: (BuildContext context) => const Center(child: _InteractiveChipRow()),
    ),
  ],
);

class _InteractiveChipRow extends StatefulWidget {
  const _InteractiveChipRow();

  @override
  State<_InteractiveChipRow> createState() => _InteractiveChipRowState();
}

class _InteractiveChipRowState extends State<_InteractiveChipRow> {
  String _selected = 'L';

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      children: fmEditItemSheetUnitChips
          .map(
            (String unit) => FmChip(
              label: unit,
              selected: unit == _selected,
              onTap: () => setState(() => _selected = unit),
            ),
          )
          .toList(),
    );
  }
}
