// Widgetbook use-cases for `FmCollaboratorsSheet` (spec 008, FR-007). Only
// ever imported from `lib/widgetbook_main.dart` — the `widgetbook` package
// must never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec (`specs/008-design-system-component-
// library/extractions/CollaboratorsSheet.md`): a populated list (opened
// live so the remove-confirm flow is exercisable per FR-005c — tapping
// Remove opens the real `FmConfirmDialog`, confirming actually drops the
// row from local state), a single-person list, the empty state reached by
// removing everyone, and both themes via the global `ThemeAddon`.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmCollaboratorsSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Populated (remove-confirm is live-interactive)',
      builder: (BuildContext context) => const _OpenSheetDemo(
        buttonLabel: 'Open shared-with sheet',
        initialPeople: <FmCollaboratorPerson>[
          FmCollaboratorPerson(id: '1', name: 'Priya Patel', email: 'priya@example.com'),
          FmCollaboratorPerson(id: '2', name: 'Sam Rivera', email: 'sam@example.com'),
          FmCollaboratorPerson(id: '3', name: 'Jordan Lee', email: 'jordan.lee@example.com'),
        ],
      ),
    ),
    WidgetbookUseCase(
      name: 'Single collaborator',
      builder: (BuildContext context) => const _OpenSheetDemo(
        buttonLabel: 'Open shared-with sheet',
        initialPeople: <FmCollaboratorPerson>[
          FmCollaboratorPerson(id: '1', name: 'Priya Patel', email: 'priya@example.com'),
        ],
      ),
    ),
    WidgetbookUseCase(
      name: 'Empty (reached by removing everyone)',
      builder: (BuildContext context) => const _OpenSheetDemo(
        buttonLabel: 'Open shared-with sheet (starts empty)',
        initialPeople: <FmCollaboratorPerson>[],
      ),
    ),
  ],
);

/// A button that opens a stateful demo via `showFmBottomSheet`, so the
/// sheet's real drag-to-dismiss/backdrop-dismiss/remove-confirm behaviors
/// are all exercisable live in the viewer rather than shown as a static
/// state (FR-005c). State lives in this demo wrapper (not
/// `FmCollaboratorsSheet` itself, which is stateless and caller-owned —
/// see the widget's own doc comment) so a confirmed removal visibly drops
/// the row.
class _OpenSheetDemo extends StatefulWidget {
  const _OpenSheetDemo({required this.buttonLabel, required this.initialPeople});

  final String buttonLabel;
  final List<FmCollaboratorPerson> initialPeople;

  @override
  State<_OpenSheetDemo> createState() => _OpenSheetDemoState();
}

class _OpenSheetDemoState extends State<_OpenSheetDemo> {
  late List<FmCollaboratorPerson> _people = widget.initialPeople;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton(
        onPressed: () => showFmBottomSheet<void>(
          context,
          builder: (BuildContext sheetContext) => StatefulBuilder(
            builder: (BuildContext context, StateSetter setSheetState) {
              return FmCollaboratorsSheet(
                people: _people,
                onRemovePerson: (FmCollaboratorPerson person) async {
                  setState(() => _people = _people.where((p) => p.id != person.id).toList());
                  setSheetState(() {});
                },
              );
            },
          ),
        ),
        child: Text(widget.buttonLabel, textAlign: TextAlign.center),
      ),
    );
  }
}
