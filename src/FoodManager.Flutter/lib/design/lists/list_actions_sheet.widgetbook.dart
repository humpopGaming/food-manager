// Widgetbook use-cases for `FmListActionsSheet` (spec 008, FR-007). Only
// ever imported from `lib/widgetbook_main.dart` — the `widgetbook` package
// must never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec (`specs/008-design-system-component-
// library/extractions/ListActionsSheet.md`): owner view (Share/Duplicate/
// Delete/Voice, no Leave), non-owner/shared-to-me view (Duplicate/Leave
// only), the duplicate sub-panel opened live (with back nav back to the
// main panel), and both themes via the global `ThemeAddon`. Demo data
// mirrors realistic list names from the prototype's own examples ("Whole
// foods" for an owned list, "Roommate's groceries" for a list shared to
// this device).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmListActionsSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Owner view (Share/Duplicate/Delete/Voice, no Leave)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open list actions ("Whole foods", owner)',
        builder: (BuildContext context) => FmListActionsSheet(
          currentName: 'Whole foods',
          isOwner: true,
          onRename: (String name) async => debugPrint('rename: $name'),
          onDuplicate: (FmDuplicateListOption option) async =>
              debugPrint('duplicate: ${option.name}'),
          onShare: () => debugPrint('share'),
          onDelete: () => debugPrint('delete'),
          voiceAssistanceLabel: 'Set as Alexa voice list',
          onVoiceAssistance: () => debugPrint('designate voice list'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Non-owner / shared-to-me view (Duplicate + Leave only)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open list actions ("Roommate\'s groceries", member)',
        builder: (BuildContext context) => FmListActionsSheet(
          currentName: "Roommate's groceries",
          isOwner: false,
          onRename: (String name) async => debugPrint('rename: $name'),
          onDuplicate: (FmDuplicateListOption option) async =>
              debugPrint('duplicate: ${option.name}'),
          onLeave: () => debugPrint('leave'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Duplicate sub-panel (open live, back returns to main panel)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open list actions, then tap "Duplicate list"',
        builder: (BuildContext context) => FmListActionsSheet(
          currentName: 'Whole foods',
          isOwner: true,
          onRename: (String name) async => debugPrint('rename: $name'),
          onDuplicate: (FmDuplicateListOption option) async =>
              debugPrint('duplicate: ${option.name}'),
          onShare: () => debugPrint('share'),
          onDelete: () => debugPrint('delete'),
          voiceAssistanceLabel: 'Set as Alexa voice list',
          onVoiceAssistance: () => debugPrint('designate voice list'),
        ),
      ),
    ),
  ],
);

/// A button that opens [builder] via `showFmBottomSheet`, so the sheet's
/// real drag-to-dismiss/backdrop-dismiss/rename/duplicate behaviors are all
/// exercisable live in the viewer rather than shown as a static state
/// (FR-005c).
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
