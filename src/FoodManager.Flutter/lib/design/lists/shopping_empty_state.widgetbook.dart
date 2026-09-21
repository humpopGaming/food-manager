// Widgetbook use-cases for `FmShoppingEmptyState` (spec 008, FR-007).
library;

import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmShoppingEmptyState',
  useCases: [
    WidgetbookUseCase(
      name: 'Static — zero items on the list',
      builder: (context) => FmShoppingEmptyState(onAddStaple: (_) {}),
    ),
  ],
);
