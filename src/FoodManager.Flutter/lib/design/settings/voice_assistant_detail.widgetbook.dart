// Widgetbook use-cases for `FmVoiceAssistantDetail` (spec 008, FR-007).
// Only ever imported from `lib/widgetbook_main.dart` — the `widgetbook`
// package must never leak into the production entrypoint (SC-004).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmVoiceAssistantDetail',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Disabled (enable affordance)',
      builder: (BuildContext context) => _Scaffolded(
        child: FmVoiceAssistantDetail(
          statusLabel: 'Disabled',
          statusEnabled: false,
          toggleLabel: 'Enable Amazon Alexa',
          toggleIsEnableAction: true,
          onToggle: () => debugPrint('sign in with Google'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Enabled (disable affordance)',
      builder: (BuildContext context) => _Scaffolded(
        child: FmVoiceAssistantDetail(
          statusLabel: 'Enabled',
          statusEnabled: true,
          toggleLabel: 'Disable Amazon Alexa',
          toggleIsEnableAction: false,
          onToggle: () => debugPrint('disconnect Alexa'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Busy (toggle disabled, spinner shown)',
      builder: (BuildContext context) => _Scaffolded(
        child: FmVoiceAssistantDetail(
          statusLabel: 'Disabled',
          statusEnabled: false,
          toggleLabel: 'Enable Amazon Alexa',
          toggleIsEnableAction: true,
          busy: true,
          onToggle: () => debugPrint('sign in with Google'),
        ),
      ),
    ),
  ],
);

class _Scaffolded extends StatelessWidget {
  const _Scaffolded({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Scaffold(
      backgroundColor: colors.canvas,
      body: SingleChildScrollView(child: child),
    );
  }
}
