// Widgetbook use-cases for `FmVoiceAssistanceSheet` (spec 008, FR-007). Only
// ever imported from `lib/widgetbook_main.dart` — the `widgetbook` package
// must never leak into the production entrypoint (SC-004).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmVoiceAssistanceSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Alexa disabled',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open voice assistance sheet (disabled)',
        builder: (BuildContext context) => FmVoiceAssistanceSheet(
          alexaStatusLabel: 'Disabled',
          onOpenAlexaDetail: () => debugPrint('open Amazon Alexa detail page'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Alexa enabled',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open voice assistance sheet (enabled)',
        builder: (BuildContext context) => FmVoiceAssistanceSheet(
          alexaStatusLabel: 'Enabled',
          onOpenAlexaDetail: () => debugPrint('open Amazon Alexa detail page'),
        ),
      ),
    ),
  ],
);

/// A button that opens [builder] via `showFmBottomSheet`, so the sheet's
/// real drag-to-dismiss/backdrop-dismiss/Done behaviors are all exercisable
/// live in the viewer rather than shown as a static state (FR-005c).
class _OpenSheetDemo extends StatelessWidget {
  const _OpenSheetDemo({required this.buttonLabel, required this.builder});

  final String buttonLabel;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton(
        onPressed: () => showFmBottomSheet<void>(context, builder: builder),
        child: Text(buttonLabel, textAlign: TextAlign.center),
      ),
    );
  }
}
