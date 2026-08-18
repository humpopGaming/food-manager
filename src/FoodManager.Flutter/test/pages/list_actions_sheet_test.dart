import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/list_actions_sheet.dart';
import 'package:food_manager/services/invite_service.dart';
import 'package:food_manager/services/list_repository.dart' show DuplicateListMode;

void main() {
  Future<void> pumpSheet(
    WidgetTester tester, {
    required Future<void> Function(String name) rename,
    bool isOwner = true,
    bool isSignedIn = false,
    Future<InviteResult> Function(String inviteeLabel)? generateInvite,
    Future<void> Function()? delete,
    Future<void> Function(DuplicateListMode mode)? duplicate,
    Future<void> Function()? designateVoiceList,
    bool isDesignatedVoiceList = false,
    Future<void> Function()? unlinkVoiceList,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showListActionsSheet(
                context,
                currentName: 'My List',
                isOwner: isOwner,
                isSignedIn: isSignedIn,
                isDesignatedVoiceList: isDesignatedVoiceList,
                rename: rename,
                generateInvite:
                    generateInvite ?? (String _) async => InviteResult(inviteCode: '00000', expiresAt: DateTime.now()),
                delete: delete ?? () async {},
                duplicate: duplicate ?? (DuplicateListMode _) async {},
                designateVoiceList: designateVoiceList,
                unlinkVoiceList: unlinkVoiceList,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the current name pre-filled', (tester) async {
    await pumpSheet(tester, rename: (_) async {});

    expect(find.text('My List'), findsOneWidget);
  });

  testWidgets('a valid new name is committed and the sheet closes', (tester) async {
    String? renamedTo;
    await pumpSheet(tester, rename: (name) async => renamedTo = name);

    await tester.enterText(find.byType(TextField), 'Hardware Store');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(renamedTo, 'Hardware Store');
    expect(find.byType(TextField), findsNothing); // sheet closed
  });

  testWidgets('an empty name is rejected and the sheet stays open', (tester) async {
    bool renameCalled = false;
    await pumpSheet(
      tester,
      rename: (_) async {
        renameCalled = true;
        throw ArgumentError('List name must not be empty.');
      },
    );

    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(renameCalled, isTrue);
    expect(find.byType(TextField), findsOneWidget); // sheet still open
    expect(find.textContaining('cannot be empty'), findsOneWidget);
  });

  testWidgets('a "Share list" entry is present and opens the share sheet', (tester) async {
    String? labelPassed;
    await pumpSheet(
      tester,
      rename: (_) async {},
      generateInvite: (String label) async {
        labelPassed = label;
        return InviteResult(inviteCode: '04821', expiresAt: DateTime.now());
      },
    );

    expect(find.text('Share list'), findsOneWidget);
    await tester.tap(find.text('Share list'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), "Alex's phone");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-share-list-generate')));
    await tester.pumpAndSettle();

    expect(labelPassed, "Alex's phone");
    expect(find.text('04821'), findsOneWidget);
  });

  testWidgets('choosing Delete shows a confirmation dialog before calling delete', (tester) async {
    bool deleteCalled = false;
    await pumpSheet(tester, rename: (_) async {}, delete: () async => deleteCalled = true);

    await tester.tap(find.text('Delete list'));
    await tester.pumpAndSettle();

    expect(deleteCalled, isFalse);
    expect(find.text('Are you sure?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fm-confirm-dialog-confirm')));
    await tester.pumpAndSettle();

    expect(deleteCalled, isTrue);
  });

  testWidgets('cancelling the delete confirmation does not call delete', (tester) async {
    bool deleteCalled = false;
    await pumpSheet(tester, rename: (_) async {}, delete: () async => deleteCalled = true);

    await tester.tap(find.text('Delete list'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-confirm-dialog-cancel')));
    await tester.pumpAndSettle();

    expect(deleteCalled, isFalse);
  });

  testWidgets('Share and Delete are hidden for a non-owner, but Duplicate remains', (tester) async {
    await pumpSheet(tester, rename: (_) async {}, isOwner: false);

    expect(find.text('Share list'), findsNothing);
    expect(find.text('Delete list'), findsNothing);
    expect(find.text('Duplicate list'), findsOneWidget);
  });

  testWidgets('"Set as Alexa voice list" is hidden when signed out, even for an owner', (tester) async {
    await pumpSheet(tester, rename: (_) async {}, isOwner: true, isSignedIn: false);

    expect(find.text('Set as Alexa voice list'), findsNothing);
  });

  testWidgets('"Set as Alexa voice list" is hidden for a non-owner, even when signed in', (tester) async {
    await pumpSheet(tester, rename: (_) async {}, isOwner: false, isSignedIn: true);

    expect(find.text('Set as Alexa voice list'), findsNothing);
  });

  testWidgets('"Set as Alexa voice list" is shown for a signed-in owner and calls the callback', (tester) async {
    bool designateCalled = false;
    await pumpSheet(
      tester,
      rename: (_) async {},
      isOwner: true,
      isSignedIn: true,
      designateVoiceList: () async => designateCalled = true,
    );

    expect(find.text('Set as Alexa voice list'), findsOneWidget);
    await tester.tap(find.text('Set as Alexa voice list'));
    await tester.pumpAndSettle();

    expect(designateCalled, isTrue);
  });

  testWidgets('shows "Unlink Alexa voice list" instead when this list is already designated', (tester) async {
    await pumpSheet(
      tester,
      rename: (_) async {},
      isOwner: true,
      isSignedIn: true,
      isDesignatedVoiceList: true,
    );

    expect(find.text('Set as Alexa voice list'), findsNothing);
    expect(find.text('Unlink Alexa voice list'), findsOneWidget);
  });

  testWidgets('"Unlink Alexa voice list" calls the unlink callback, not designate', (tester) async {
    bool unlinkCalled = false;
    bool designateCalled = false;
    await pumpSheet(
      tester,
      rename: (_) async {},
      isOwner: true,
      isSignedIn: true,
      isDesignatedVoiceList: true,
      designateVoiceList: () async => designateCalled = true,
      unlinkVoiceList: () async => unlinkCalled = true,
    );

    await tester.tap(find.text('Unlink Alexa voice list'));
    await tester.pumpAndSettle();

    expect(unlinkCalled, isTrue);
    expect(designateCalled, isFalse);
  });

  testWidgets('choosing Duplicate opens the mode picker and duplicates in the chosen mode', (tester) async {
    DuplicateListMode? modeChosen;
    await pumpSheet(
      tester,
      rename: (_) async {},
      duplicate: (mode) async => modeChosen = mode,
    );

    await tester.tap(find.text('Duplicate list'));
    await tester.pumpAndSettle();

    expect(find.text('Whole list'), findsOneWidget);
    expect(find.text('Unpurchased items'), findsOneWidget);
    expect(find.text('Purchased items'), findsOneWidget);
    expect(find.text('Empty list'), findsOneWidget);

    await tester.tap(find.text('Unpurchased items'));
    await tester.pumpAndSettle();

    expect(modeChosen, DuplicateListMode.unpurchased);
  });

  testWidgets('the mode picker\'s back arrow returns without duplicating', (tester) async {
    bool duplicateCalled = false;
    await pumpSheet(
      tester,
      rename: (_) async {},
      duplicate: (_) async => duplicateCalled = true,
    );

    await tester.tap(find.text('Duplicate list'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('fm-list-actions-duplicate-back')));
    await tester.pumpAndSettle();

    expect(duplicateCalled, isFalse);
    expect(find.text('Whole list'), findsNothing);
  });
}
