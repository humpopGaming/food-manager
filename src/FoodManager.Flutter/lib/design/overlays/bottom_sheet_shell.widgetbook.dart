// Widgetbook use-cases for the shared `FmBottomSheet` shell (spec 008,
// FR-007). Only ever imported from `lib/widgetbook_main.dart` — the
// `widgetbook` package must never leak into the production entrypoint
// (SC-004).
//
// Covers the shell in isolation (arbitrary content, with/without the Done
// link) so it can be signed off as a standalone reusable primitive ahead
// of every sheet that composes it (`FmListActionsSheet` today; share/edit
// sheets later). Both drag-to-dismiss and backdrop-dismiss are exercisable
// live since the demo opens the shell via `showFmBottomSheet` (FR-005c).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmBottomSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'With a trailing Done link',
      builder: (BuildContext context) => _OpenSheetDemo(
        builder: (BuildContext context) => FmBottomSheet(
          onDone: () => Navigator.of(context).maybePop(),
          child: const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 28),
            child: Text('Arbitrary sheet content goes here.'),
          ),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Without a Done link (content owns its own header)',
      builder: (BuildContext context) => _OpenSheetDemo(
        builder: (BuildContext context) => const FmBottomSheet(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: Text(
              'A sheet like FmListActionsSheet manages its own header '
              'instead of using the shell\'s Done slot.',
            ),
          ),
        ),
      ),
    ),
  ],
);

class _OpenSheetDemo extends StatelessWidget {
  const _OpenSheetDemo({required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton(
        onPressed: () => showFmBottomSheet<void>(context, builder: builder),
        child: const Text('Open sheet (drag handle down or tap backdrop to dismiss)'),
      ),
    );
  }
}
