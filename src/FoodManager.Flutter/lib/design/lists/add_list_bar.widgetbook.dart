// Widgetbook use-cases for `FmAddListBar` (spec 008, FR-007). Only ever
// imported from `lib/widgetbook_main.dart` — the `widgetbook` package must
// never leak into the production entrypoint (SC-004).
//
// A single interactive use-case: typing, Enter-to-submit, and the
// enable/disable + title-casing behavior are all exercisable live (per
// the extraction spec's title-casing-at-submit finding), with submitted
// names appended below so the result is visible.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmAddListBar',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Interactive — type, then Enter or tap + (title-cases on submit)',
      builder: (BuildContext context) => const _AddListBarDemo(),
    ),
  ],
);

class _AddListBarDemo extends StatefulWidget {
  const _AddListBarDemo();

  @override
  State<_AddListBarDemo> createState() => _AddListBarDemoState();
}

class _AddListBarDemoState extends State<_AddListBarDemo> {
  final List<String> _submitted = <String>[];

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _submitted.isEmpty
                ? 'Type a name (e.g. "camping trip") and submit.'
                : 'Submitted: ${_submitted.join(', ')}',
            style: const TextStyle(color: Colors.white),
          ),
        ),
        FmAddListBar(
          onSubmit: (String name) => setState(() => _submitted.add(name)),
        ),
      ],
    );
  }
}
