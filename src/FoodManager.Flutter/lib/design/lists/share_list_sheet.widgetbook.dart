// Widgetbook use-cases for `FmShareListSheet` (spec 008, FR-007). Only ever
// imported from `lib/widgetbook_main.dart` — the `widgetbook` package must
// never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec (`specs/008-design-system-component-
// library/extractions/ShareListSheet.md`): the placeholder code state (open
// live, before generating), the revealed state reached by actually typing a
// name and generating (so the reveal animation/share-via row are
// exercisable live per FR-005c), a slow/loading generate to show the
// in-flight state, a failing generate to show the retry state, and both
// themes via the global `ThemeAddon`.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmShareListSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Generate a code (type a name, tap generate)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open share sheet',
        builder: (BuildContext context) => FmShareListSheet(
          generateCode: (String name) async {
            await Future<void>.delayed(const Duration(milliseconds: 400));
            return '48213';
          },
          onShareText: (String label, String code) => debugPrint('share via $label: $code'),
          onShareWhatsApp: (String label, String code) => debugPrint('share via $label: $code'),
          onCopyCode: (String code) => debugPrint('copy: $code'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Generate failure (shows retry)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open share sheet (always fails)',
        builder: (BuildContext context) => FmShareListSheet(
          generateCode: (String name) async {
            await Future<void>.delayed(const Duration(milliseconds: 300));
            throw Exception('network down');
          },
        ),
      ),
    ),
  ],
);

/// A button that opens [builder] via `showFmBottomSheet`, so the sheet's
/// real drag-to-dismiss/backdrop-dismiss/generate/reveal/share-via
/// behaviors are all exercisable live in the viewer rather than shown as a
/// static state (FR-005c).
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
