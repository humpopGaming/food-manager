// Widgetbook use-cases for `FmAddItemBar` (spec 008, FR-007).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmAddItemBar',
  useCases: [
    WidgetbookUseCase(
      name: 'Interactive — type a name, adjust quantity, submit',
      builder: (context) => const _AddItemBarDemo(),
    ),
  ],
);

class _AddItemBarDemo extends StatefulWidget {
  const _AddItemBarDemo();

  @override
  State<_AddItemBarDemo> createState() => _AddItemBarDemoState();
}

class _AddItemBarDemoState extends State<_AddItemBarDemo> {
  final List<String> _submitted = [];

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _submitted.isEmpty
                ? 'Type an item (e.g. "Sourdough") and submit.'
                : 'Submitted: ${_submitted.join(', ')}',
            style: const TextStyle(color: Colors.white),
          ),
        ),
        FmAddItemBar(
          onSubmit: (name, qty, {required bool viaKeyboard}) =>
              setState(() => _submitted.add('$name x$qty')),
        ),
      ],
    );
  }
}
