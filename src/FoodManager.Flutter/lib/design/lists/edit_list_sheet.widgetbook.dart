// Widgetbook use-cases for `FmEditListSheet` (STITCH-HANDOVER.md §15/§16).
// Only ever imported from `lib/widgetbook_main.dart` — the `widgetbook`
// package must never leak into the production entrypoint (SC-004).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmEditListSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Owner, not connected to Alexa',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-list sheet (owner, not connected)',
        currentName: 'Weekly Essentials & Groceries',
        isOwner: true,
        alexaState: FmEditListAlexaState.notConnected,
      ),
    ),
    WidgetbookUseCase(
      name: 'Owner, this list is the Alexa voice list',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-list sheet (owner, thisList)',
        currentName: 'Weekly Essentials & Groceries',
        currentColor: 'sky-blue',
        currentTextColor: 'citrus-amber',
        currentOutlineColor: 'coral',
        isOwner: true,
        alexaState: FmEditListAlexaState.thisList,
        alexaEmail: 'alice@example.com',
      ),
    ),
    WidgetbookUseCase(
      name: 'Non-owner, another list is the Alexa voice list',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open edit-list sheet (non-owner, otherList)',
        currentName: 'Pantry Restock',
        isOwner: false,
        alexaState: FmEditListAlexaState.otherList,
        otherListName: 'Weekly Essentials & Groceries',
      ),
    ),
  ],
);

class _OpenSheetDemo extends StatelessWidget {
  const _OpenSheetDemo({
    required this.buttonLabel,
    required this.currentName,
    required this.isOwner,
    required this.alexaState,
    this.currentTextColor,
    this.currentOutlineColor,
    this.currentColor,
    this.alexaEmail,
    this.otherListName,
  });

  final String buttonLabel;
  final String currentName;
  final String? currentColor;
  final String? currentTextColor;
  final String? currentOutlineColor;
  final bool isOwner;
  final FmEditListAlexaState alexaState;
  final String? alexaEmail;
  final String? otherListName;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton(
        onPressed: () => showFmEditListSheet(
          context,
          currentName: currentName,
          currentColor: currentColor,
          currentTextColor: currentTextColor,
          currentOutlineColor: currentOutlineColor,
          isOwner: isOwner,
          alexaState: alexaState,
          alexaEmail: alexaEmail,
          otherListName: otherListName,
          onSave: (FmEditListResult r) => debugPrint('saved: ${r.name} / ${r.color} / ${r.textColor} / ${r.outlineColor}'),
          onDuplicate: () => debugPrint('duplicate'),
          onDelete: () => debugPrint('delete'),
          onShare: isOwner ? () => debugPrint('share') : null,
          onConnectToAlexa: () => debugPrint('connectToAlexa'),
          onUseThisListForAlexa: () => debugPrint('useThisListForAlexa'),
          onStopUsingThisListForAlexa: () => debugPrint('stopUsingThisListForAlexa'),
        ),
        child: Text(buttonLabel, textAlign: TextAlign.center),
      ),
    );
  }
}
