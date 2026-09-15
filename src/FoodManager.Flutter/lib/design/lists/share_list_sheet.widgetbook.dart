// Widgetbook use-cases for `FmShareListSheet` (STITCH-HANDOVER.md §6). Only
// ever imported from `lib/widgetbook_main.dart` — the `widgetbook` package
// must never leak into the production entrypoint (SC-004).
//
// Covers: the pre-generation state (recipient field + Generate button), the
// generated-code state (code card + quick-share row + collaborators
// preview, reached live by typing a name and generating), a slow/loading
// generate, a failing generate (retry state), and a failing collaborators
// load (retry state) — plus both themes via the global `ThemeAddon`.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final List<FmCollaboratorPerson> _demoCollaborators = <FmCollaboratorPerson>[
  FmCollaboratorPerson(
    id: 'device-owner',
    label: 'Sarah Jenkins',
    isOwner: true,
    joinedAt: DateTime(2026, 8, 1),
  ),
  FmCollaboratorPerson(
    id: 'device-alex',
    label: 'Alex River',
    isOwner: false,
    joinedAt: DateTime(2026, 9, 1),
  ),
];

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmShareListSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Generate a code (type a name, tap generate)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open share sheet',
        builder: (BuildContext context) => FmShareListSheet(
          listName: 'Weekly Essentials & Groceries',
          viewerDeviceId: 'device-owner',
          generateInvite: (String name) async {
            await Future<void>.delayed(const Duration(milliseconds: 400));
            return FmShareInviteResult(
              code: '48213',
              expiresAt: DateTime.now().add(const Duration(hours: 1)),
            );
          },
          loadCollaborators: () async => _demoCollaborators,
          onShareText: (String code) => debugPrint('share text: $code'),
          onShareWhatsApp: (String code) => debugPrint('share whatsapp: $code'),
          onCopyCode: (String code) => debugPrint('copy: $code'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Generate failure (shows retry)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open share sheet (always fails)',
        builder: (BuildContext context) => FmShareListSheet(
          listName: 'Weekly Essentials & Groceries',
          viewerDeviceId: 'device-owner',
          generateInvite: (String name) async {
            await Future<void>.delayed(const Duration(milliseconds: 300));
            throw Exception('network down');
          },
          loadCollaborators: () async => _demoCollaborators,
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Collaborators preview fails to load',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open share sheet (collaborators offline)',
        builder: (BuildContext context) => FmShareListSheet(
          listName: 'Weekly Essentials & Groceries',
          viewerDeviceId: 'device-owner',
          generateInvite: (String name) async => FmShareInviteResult(
            code: '90210',
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
          ),
          loadCollaborators: () async {
            await Future<void>.delayed(const Duration(milliseconds: 300));
            throw Exception('offline');
          },
        ),
      ),
    ),
  ],
);

/// A button that opens [builder] as a modal bottom sheet, so the sheet's
/// real generate/reveal/quick-share/collaborators behaviors are all
/// exercisable live in the viewer rather than shown as a static state.
class _OpenSheetDemo extends StatelessWidget {
  const _OpenSheetDemo({required this.buttonLabel, required this.builder});

  final String buttonLabel;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          backgroundColor: Colors.transparent,
          isScrollControlled: true,
          builder: builder,
        ),
        child: Text(buttonLabel, textAlign: TextAlign.center),
      ),
    );
  }
}
