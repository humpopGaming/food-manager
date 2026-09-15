import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart' show FmCollaboratorPerson;
import 'package:food_manager/pages/list_actions_sheet.dart';
import 'package:food_manager/services/invite_service.dart';
import 'package:food_manager/services/list_repository.dart' show DuplicateListMode;

Future<void> _pumpSheet(
  WidgetTester tester, {
  required Future<void> Function(String name) rename,
  Future<InviteResult> Function(String inviteeLabel)? generateInvite,
  Future<void> Function()? delete,
  Future<void> Function(DuplicateListMode mode)? duplicate,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showListActionsSheet(
              context,
              currentName: 'My List',
              isOwner: true,
              offline: true,
              rename: rename,
              generateInvite:
                  generateInvite ?? (String _) async => InviteResult(inviteCode: '00000', expiresAt: DateTime.now()),
              viewerDeviceId: 'device-1',
              loadCollaborators: () async => <FmCollaboratorPerson>[],
              delete: delete ?? () async {},
              duplicate: duplicate ?? (DuplicateListMode _) async {},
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

void main() {
  testWidgets('rename still works when the voice-link check failed', (tester) async {
    String? renamedTo;
    await _pumpSheet(tester, rename: (String name) async => renamedTo = name);

    await tester.enterText(find.byType(TextField), 'Hardware Store');
    await tester.tap(find.widgetWithText(TextButton, 'Done'));
    await tester.pumpAndSettle();

    expect(renamedTo, 'Hardware Store');
  });

  testWidgets('duplicate still works when the voice-link check failed', (tester) async {
    DuplicateListMode? modeChosen;
    await _pumpSheet(tester, rename: (String _) async {}, duplicate: (DuplicateListMode mode) async => modeChosen = mode);

    await tester.tap(find.text('Duplicate list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Whole list'));
    await tester.pumpAndSettle();

    expect(modeChosen, DuplicateListMode.whole);
  });

  testWidgets('delete still works when the voice-link check failed', (tester) async {
    bool deleteCalled = false;
    await _pumpSheet(tester, rename: (String _) async {}, delete: () async => deleteCalled = true);

    await tester.tap(find.text('Delete list'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(deleteCalled, isTrue);
  });

  testWidgets('share still works when the voice-link check failed', (tester) async {
    String? labelPassed;
    await _pumpSheet(
      tester,
      rename: (String _) async {},
      generateInvite: (String label) async {
        labelPassed = label;
        return InviteResult(inviteCode: '04821', expiresAt: DateTime.now());
      },
    );

    await tester.tap(find.text('Share list'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), "Alex's phone");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-share-list-generate')));
    await tester.pumpAndSettle();

    expect(labelPassed, "Alex's phone");
  });
}
