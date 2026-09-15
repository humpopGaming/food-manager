import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart' show FmCollaboratorPerson;
import 'package:food_manager/pages/list_actions_sheet.dart';
import 'package:food_manager/services/alexa_connection_service.dart' show DrawerAlexaState;
import 'package:food_manager/services/invite_service.dart';
import 'package:food_manager/services/list_repository.dart' show DuplicateListMode;
import 'package:food_manager/theme.dart';

void main() {
  Future<String?> pumpSheet(
    WidgetTester tester, {
    required Future<void> Function(String name) rename,
    bool isOwner = true,
    Future<InviteResult> Function(String inviteeLabel)? generateInvite,
    String viewerDeviceId = 'device-1',
    Future<List<FmCollaboratorPerson>> Function()? loadCollaborators,
    Future<void> Function()? delete,
    Future<void> Function(DuplicateListMode mode)? duplicate,
    DrawerAlexaState alexaState = DrawerAlexaState.notConnected,
    String? alexaEmail,
    String? otherListName,
    bool offline = false,
    Future<void> Function()? connectToAlexa,
    Future<void> Function()? useThisListForAlexa,
    Future<void> Function()? stopUsingThisListForAlexa,
  }) async {
    String? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async => result = await () async {
                await showListActionsSheet(
                  context,
                  currentName: 'My List',
                  isOwner: isOwner,
                  rename: rename,
                  generateInvite:
                      generateInvite ?? (String _) async => InviteResult(inviteCode: '00000', expiresAt: DateTime.now()),
                  viewerDeviceId: viewerDeviceId,
                  loadCollaborators: loadCollaborators ?? () async => <FmCollaboratorPerson>[],
                  delete: delete ?? () async {},
                  duplicate: duplicate ?? (DuplicateListMode _) async {},
                  alexaState: alexaState,
                  alexaEmail: alexaEmail,
                  otherListName: otherListName,
                  offline: offline,
                  connectToAlexa: connectToAlexa,
                  useThisListForAlexa: useThisListForAlexa,
                  stopUsingThisListForAlexa: stopUsingThisListForAlexa,
                );
                return result;
              }(),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('shows the current name pre-filled', (tester) async {
    await pumpSheet(tester, rename: (_) async {});
    expect(find.text('My List'), findsOneWidget);
  });

  testWidgets('a valid new name is committed and the sheet closes', (tester) async {
    String? renamedTo;
    await pumpSheet(tester, rename: (name) async => renamedTo = name);

    await tester.enterText(find.byType(TextField), 'Hardware Store');
    await tester.tap(find.widgetWithText(TextButton, 'Done'));
    await tester.pumpAndSettle();

    expect(renamedTo, 'Hardware Store');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('an empty name is rejected and the sheet stays open', (tester) async {
    await pumpSheet(tester, rename: (_) async => throw ArgumentError('empty'));

    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.widgetWithText(TextButton, 'Done'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.textContaining('cannot be empty'), findsOneWidget);
  });

  testWidgets('Share and Delete are hidden for a non-owner, but Duplicate remains', (tester) async {
    await pumpSheet(tester, rename: (_) async {}, isOwner: false);

    expect(find.text('Share list'), findsNothing);
    expect(find.text('Delete list'), findsNothing);
    expect(find.text('Duplicate list'), findsOneWidget);
  });

  testWidgets('choosing Delete shows a confirmation dialog before calling delete', (tester) async {
    bool deleteCalled = false;
    await pumpSheet(tester, rename: (_) async {}, delete: () async => deleteCalled = true);

    await tester.tap(find.text('Delete list'));
    await tester.pumpAndSettle();
    expect(deleteCalled, isFalse);
    // A11Y (WCAG 1.4.3): the dialog body uses textSecondary, not the 3.64:1 textMuted.
    final Text body = tester.widget(find.text('This list and all its items will be permanently removed.'));
    expect(body.style!.color, AppColors.textSecondary);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(deleteCalled, isTrue);
  });

  // ── spec 012: the four-state Alexa matrix (FR-024) ────────────────────────

  testWidgets('notConnected → "Connect to Alexa" starts the flow', (tester) async {
    bool connect = false;
    await pumpSheet(tester, rename: (_) async {}, connectToAlexa: () async => connect = true);

    expect(find.text('Connect to Alexa'), findsOneWidget);
    await tester.tap(find.text('Connect to Alexa'));
    await tester.pumpAndSettle();
    expect(connect, isTrue);
  });

  testWidgets('thisList → "using this list" caption + "Stop using this list for Alexa"', (tester) async {
    bool stop = false;
    await pumpSheet(
      tester,
      rename: (_) async {},
      alexaState: DrawerAlexaState.thisList,
      alexaEmail: 'alice@example.com',
      stopUsingThisListForAlexa: () async => stop = true,
    );

    expect(find.text('Alexa connected · alice@example.com — using this list'), findsOneWidget);
    await tester.tap(find.text('Stop using this list for Alexa'));
    await tester.pumpAndSettle();
    expect(stop, isTrue);
  });

  testWidgets('otherList → \'Alexa is using "B"\' + "Use this list instead"', (tester) async {
    bool use = false;
    await pumpSheet(
      tester,
      rename: (_) async {},
      alexaState: DrawerAlexaState.otherList,
      otherListName: 'Weekly Shop',
      useThisListForAlexa: () async => use = true,
    );

    expect(find.text('Alexa is using "Weekly Shop"'), findsOneWidget);
    await tester.tap(find.text('Use this list instead'));
    await tester.pumpAndSettle();
    expect(use, isTrue);
  });

  testWidgets('noListChosen → "no list chosen yet" + "Use this list for Alexa"', (tester) async {
    bool use = false;
    await pumpSheet(
      tester,
      rename: (_) async {},
      alexaState: DrawerAlexaState.noListChosen,
      useThisListForAlexa: () async => use = true,
    );

    expect(find.textContaining('no list chosen yet'), findsOneWidget);
    await tester.tap(find.text('Use this list for Alexa'));
    await tester.pumpAndSettle();
    expect(use, isTrue);
  });

  testWidgets('a non-owner sees the "other list" info but no re-point action', (tester) async {
    await pumpSheet(
      tester,
      rename: (_) async {},
      isOwner: false,
      alexaState: DrawerAlexaState.otherList,
      otherListName: 'Weekly Shop',
    );

    expect(find.text('Alexa is using "Weekly Shop"'), findsOneWidget);
    expect(find.text('Use this list instead'), findsNothing);
  });

  testWidgets('offline + not connected shows a muted "No network connection" caption under Connect', (tester) async {
    await pumpSheet(
      tester,
      rename: (_) async {},
      alexaState: DrawerAlexaState.notConnected,
      offline: true,
    );

    expect(find.text('Connect to Alexa'), findsOneWidget);
    expect(find.text('No network connection'), findsOneWidget);
    // Never a blocking "couldn't refresh / Retry" affordance any more.
    expect(find.textContaining("Couldn't refresh"), findsNothing);
    expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
  });

  testWidgets('offline while already connected shows no extra caption — last-known state stands', (tester) async {
    await pumpSheet(
      tester,
      rename: (_) async {},
      alexaState: DrawerAlexaState.thisList,
      offline: true,
    );

    expect(find.text('No network connection'), findsNothing);
    expect(find.text('Delete list'), findsOneWidget);
    expect(find.text('Share list'), findsOneWidget);
  });
}
