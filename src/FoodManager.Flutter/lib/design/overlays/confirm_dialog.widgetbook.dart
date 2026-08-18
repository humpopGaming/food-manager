// Widgetbook use-cases for `FmConfirmDialog` (spec 008, FR-007). Only ever
// imported from `lib/widgetbook_main.dart` — the `widgetbook` package must
// never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec (`specs/008-design-system-component-
// library/extractions/ConfirmDialogs.md`), realistic copy from all three
// prototype instances (delete list / leave list / remove person) — the
// only visual variant is the red confirm button, since every dialog the
// prototype actually shows is destructive; a non-danger variant was cut
// per the project's YAGNI rule rather than demoed here with invented copy
// (see `confirm_dialog.dart`'s header). Backdrop-dismiss and
// cancel/confirm are all exercisable live since each demo opens the
// dialog via `showFmConfirmDialog` (FR-005c). Both themes via the global
// `ThemeAddon`.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmConfirmDialog',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Delete list',
      builder: (BuildContext context) => _OpenDialogDemo(
        buttonLabel: 'Delete "Whole foods"',
        onOpen: (BuildContext context) => showFmConfirmDialog(
          context,
          title: 'Are you sure?',
          body: 'This list and its items will be deleted.',
          confirmLabel: 'Delete',
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Leave list',
      builder: (BuildContext context) => _OpenDialogDemo(
        buttonLabel: 'Leave "Roommate\'s groceries"',
        onOpen: (BuildContext context) => showFmConfirmDialog(
          context,
          title: 'Are you sure?',
          body: "You'll lose access to this shared list.",
          confirmLabel: 'Leave',
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Remove person',
      builder: (BuildContext context) => _OpenDialogDemo(
        buttonLabel: 'Remove "Jordan"',
        onOpen: (BuildContext context) => showFmConfirmDialog(
          context,
          title: 'Remove this person?',
          body: "They'll lose access to this shopping list.",
          confirmLabel: 'Remove',
        ),
      ),
    ),
  ],
);

/// A button that opens the dialog via [onOpen] and reports the resolved
/// confirm/cancel result, so the confirm/cancel/backdrop-dismiss behaviors
/// are all exercisable live in the viewer (FR-005c).
class _OpenDialogDemo extends StatefulWidget {
  const _OpenDialogDemo({required this.buttonLabel, required this.onOpen});

  final String buttonLabel;
  final Future<bool> Function(BuildContext context) onOpen;

  @override
  State<_OpenDialogDemo> createState() => _OpenDialogDemoState();
}

class _OpenDialogDemoState extends State<_OpenDialogDemo> {
  String? _lastResult;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ElevatedButton(
            onPressed: () async {
              final bool confirmed = await widget.onOpen(context);
              setState(() => _lastResult = confirmed ? 'confirmed' : 'cancelled');
            },
            child: Text(widget.buttonLabel, textAlign: TextAlign.center),
          ),
          if (_lastResult != null) ...<Widget>[
            const SizedBox(height: 12),
            Text('Last result: $_lastResult'),
          ],
        ],
      ),
    );
  }
}
