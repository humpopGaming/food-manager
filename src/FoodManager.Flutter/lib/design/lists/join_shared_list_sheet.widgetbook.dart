// Widgetbook use-cases for `FmJoinSharedListSheet` (spec 008, FR-007). Only
// ever imported from `lib/widgetbook_main.dart` — the `widgetbook` package
// must never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec (`specs/008-design-system-component-
// library/extractions/JoinSharedListSheet.md`): empty entry (default open),
// a slow join to show the loading state, a failure that always shows the
// error slot, and both themes via the global `ThemeAddon`. All are opened
// live via `showFmBottomSheet` so auto-advance/backspace/paste/join-button
// gating are genuinely exercisable in the viewer, not shown as static
// states only (FR-005c).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmJoinSharedListSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Empty — type or paste a code (e.g. 48213) and Join',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open join sheet',
        builder: (BuildContext context) => FmJoinSharedListSheet(
          onSubmit: (String code) async {
            await Future<void>.delayed(const Duration(milliseconds: 400));
            debugPrint('joined with code: $code');
          },
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Always fails (shows the error slot)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open join sheet (always fails)',
        builder: (BuildContext context) => FmJoinSharedListSheet(
          onSubmit: (String code) async {
            await Future<void>.delayed(const Duration(milliseconds: 300));
            throw Exception('rejected');
          },
          errorMessage: (Object error) => "We couldn't find that code. Check it and try again.",
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Slow join (shows the loading state)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open join sheet (slow)',
        builder: (BuildContext context) => FmJoinSharedListSheet(
          onSubmit: (String code) async {
            await Future<void>.delayed(const Duration(seconds: 2));
          },
        ),
      ),
    ),
  ],
);

/// A button that opens [builder] via `showFmBottomSheet`, so the sheet's
/// real drag-to-dismiss/backdrop-dismiss/auto-advance/paste/join behaviors
/// are all exercisable live in the viewer rather than shown as a static
/// state (FR-005c).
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
