// Widgetbook use-cases for `FmShoppingProgressBar` (spec 008, FR-007).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmShoppingProgressBar',
  useCases: [
    WidgetbookUseCase(
      name: 'Interactive — slider drives progress',
      builder: (context) => const _ProgressBarDemo(),
    ),
  ],
);

class _ProgressBarDemo extends StatefulWidget {
  const _ProgressBarDemo();

  @override
  State<_ProgressBarDemo> createState() => _ProgressBarDemoState();
}

class _ProgressBarDemoState extends State<_ProgressBarDemo> {
  double _progress = 0.4;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmShoppingProgressBar(progress: _progress),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(
                '${(_progress * 100).round()}% checked (5 items, e.g. Whole '
                'milk, Free range eggs, Sourdough)',
                style: const TextStyle(color: Colors.white),
              ),
              Slider(
                value: _progress,
                onChanged: (v) => setState(() => _progress = v),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
