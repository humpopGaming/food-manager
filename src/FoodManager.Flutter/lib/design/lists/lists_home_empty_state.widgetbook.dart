// Widgetbook use-case for `FmListsHomeEmptyState` (spec 008, FR-007). Only
// ever imported from `lib/widgetbook_main.dart` — the `widgetbook` package
// must never leak into the production entrypoint (SC-004).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmListsHomeEmptyState',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Zero lists',
      builder: (BuildContext context) => const Center(
        child: FmListsHomeEmptyState(),
      ),
    ),
  ],
);
