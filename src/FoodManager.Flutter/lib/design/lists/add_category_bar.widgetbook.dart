// Widgetbook use-cases for `FmAddCategoryBar` (spec 008, FR-007). Only
// ever imported from `lib/widgetbook_main.dart` — the `widgetbook` package
// must never leak into the production entrypoint (SC-004).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmAddCategoryBar',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Default (type a name to enable the submit button)',
      builder: (BuildContext context) => FmAddCategoryBar(
        onSubmit: (String name) => debugPrint('add category: $name'),
      ),
    ),
  ],
);
