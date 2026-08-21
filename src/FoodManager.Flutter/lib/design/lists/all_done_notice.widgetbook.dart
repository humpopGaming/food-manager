// Widgetbook use-cases for `FmAllDoneNotice` (spec 008, FR-007).
library;

import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmAllDoneNotice',
  useCases: [
    WidgetbookUseCase(
      name: 'Static — every item checked (list still has items)',
      builder: (context) => const FmAllDoneNotice(),
    ),
  ],
);
