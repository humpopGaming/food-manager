import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/share_list_sheet.dart';
import 'package:food_manager/services/invite_service.dart';

void main() {
  Future<void> pumpSheet(
    WidgetTester tester, {
    required Future<InviteResult> Function(String inviteeLabel) generateInvite,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showShareListSheet(context, generateInvite: generateInvite),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('opening the sheet shows the required name field, not a code yet', (tester) async {
    await pumpSheet(tester, generateInvite: (String _) async => InviteResult(inviteCode: '00000', expiresAt: DateTime.now()));

    expect(find.text('GENERATE CODE FOR:'), findsOneWidget);
    expect(find.byKey(const Key('fm-share-list-name-field')), findsOneWidget);
    expect(find.text('00000'), findsNothing);
  });

  testWidgets('the Generate button is disabled until a name is entered', (tester) async {
    await pumpSheet(tester, generateInvite: (String _) async => InviteResult(inviteCode: '00000', expiresAt: DateTime.now()));

    await tester.tap(find.byKey(const Key('fm-share-list-generate')));
    await tester.pumpAndSettle();
    expect(find.text('00000'), findsNothing);

    await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), "Alex's phone");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-share-list-generate')));
    await tester.pumpAndSettle();

    expect(find.text('00000'), findsOneWidget);
  });

  testWidgets('empty name is rejected — Generate does not call generateInvite()', (tester) async {
    bool called = false;
    await pumpSheet(
      tester,
      generateInvite: (String label) async {
        called = true;
        return InviteResult(inviteCode: '04821', expiresAt: DateTime.now());
      },
    );

    await tester.tap(find.byKey(const Key('fm-share-list-generate')));
    await tester.pumpAndSettle();

    expect(called, isFalse);
    expect(find.text('04821'), findsNothing);
  });

  testWidgets('entering a name and tapping Generate calls generateInvite(name) and displays the returned code',
      (tester) async {
    String? labelPassed;
    final expiresAt = DateTime.now().add(const Duration(hours: 1));

    await pumpSheet(
      tester,
      generateInvite: (String label) async {
        labelPassed = label;
        return InviteResult(inviteCode: '04821', expiresAt: expiresAt);
      },
    );

    await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), "Alex's phone");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-share-list-generate')));
    await tester.pumpAndSettle();

    expect(labelPassed, "Alex's phone");
    expect(find.text('04821'), findsOneWidget);
  });

  testWidgets('shows an error message when generateInvite() fails, then retries', (tester) async {
    int attempts = 0;
    await pumpSheet(
      tester,
      generateInvite: (String label) async {
        attempts++;
        if (attempts == 1) {
          throw Exception('network down');
        }
        return InviteResult(inviteCode: '04821', expiresAt: DateTime.now());
      },
    );

    await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), "Alex's phone");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-share-list-generate')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fm-share-list-retry')), findsOneWidget);
    expect(attempts, 1);

    await tester.tap(find.byKey(const Key('fm-share-list-retry')));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('04821'), findsOneWidget);
  });

  testWidgets('tapping Copy text shows a "Copied" confirmation for a couple seconds, then reverts', (tester) async {
    await pumpSheet(
      tester,
      generateInvite: (String _) async => InviteResult(inviteCode: '04821', expiresAt: DateTime.now()),
    );

    await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), "Alex's phone");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-share-list-generate')));
    await tester.pumpAndSettle();

    expect(find.text('Copy text'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fm-share-list-copy')));
    await tester.pumpAndSettle();

    expect(find.text('Copied'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(find.text('Copy text'), findsOneWidget);
  });
}
