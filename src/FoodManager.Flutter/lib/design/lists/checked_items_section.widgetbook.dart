// Widgetbook use-cases for `FmCheckedSectionHeader`/`FmAutoDeleteNotice`
// (spec 008, FR-007).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmCheckedSectionHeader',
  useCases: [
    WidgetbookUseCase(
      name: 'Interactive — tap to expand/collapse (Whole milk, Free range '
          'eggs checked)',
      builder: (context) => const _CheckedSectionDemo(),
    ),
  ],
);

class _CheckedSectionDemo extends StatefulWidget {
  const _CheckedSectionDemo();

  @override
  State<_CheckedSectionDemo> createState() => _CheckedSectionDemoState();
}

class _CheckedSectionDemoState extends State<_CheckedSectionDemo> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmCheckedSectionHeader(
          count: 2,
          expanded: _expanded,
          onTap: () => setState(() => _expanded = !_expanded),
        ),
        if (_expanded) ...[
          const FmAutoDeleteNotice(),
          const FmListRow(title: 'Whole milk', qty: '2 L', showCheckbox: true, checked: true),
          const FmListRow(title: 'Free range eggs', qty: '12', showCheckbox: true, checked: true),
        ],
      ],
    );
  }
}
