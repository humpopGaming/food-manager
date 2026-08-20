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

  testWidgets('opening the sheet shows the required label field, not a code yet', (tester) async {
    await pumpSheet(tester, generateInvite: (String _) async => InviteResult(inviteCode: '00000', expiresAt: DateTime.now()));

    expect(find.text('GENERATE CODE FOR:'), findsOneWidget);
    expect(find.byKey(const Key('inviteeLabelField')), findsOneWidget);
    expect(find.text('00000'), findsNothing);
  });

  testWidgets('the Generate button is disabled until a label is entered', (tester) async {
    await pumpSheet(tester, generateInvite: (String _) async => InviteResult(inviteCode: '00000', expiresAt: DateTime.now()));

    expect(tester.widget<IconButton>(find.byKey(const Key('generateButton'))).onPressed, isNull);

    await tester.enterText(find.byKey(const Key('inviteeLabelField')), "Alex's phone");
    await tester.pumpAndSettle();

    expect(tester.widget<IconButton>(find.byKey(const Key('generateButton'))).onPressed, isNotNull);
  });

  testWidgets('empty label is rejected — Generate does not call generateInvite()', (tester) async {
    bool called = false;
    await pumpSheet(
      tester,
      generateInvite: (String label) async {
        called = true;
        return InviteResult(inviteCode: '04821', expiresAt: DateTime.now());
      },
    );

    await tester.tap(find.byKey(const Key('generateButton')));
    await tester.pumpAndSettle();

    expect(called, isFalse);
    expect(find.text('04821'), findsNothing);
  });

  testWidgets('entering a label and tapping Generate calls generateInvite(label) and displays the returned code',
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

    await tester.enterText(find.byKey(const Key('inviteeLabelField')), "Alex's phone");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('generateButton')));
    await tester.pumpAndSettle();

    expect(labelPassed, "Alex's phone");
    expect(find.text('04821'), findsOneWidget);
  });

  testWidgets('shows an error message when generateInvite() fails, keeping the entered label for retry', (tester) async {
    int attempts = 0;
    await pumpSheet(
      tester,
      generateInvite: (String label) async {
        attempts++;
        throw Exception('network down');
      },
    );

    await tester.enterText(find.byKey(const Key('inviteeLabelField')), "Alex's phone");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('generateButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('try again'), findsOneWidget);
    expect(attempts, 1);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
  });

  testWidgets('tapping Copy code shows a check-mark for a couple seconds, then reverts', (tester) async {
    await pumpSheet(
      tester,
      generateInvite: (String _) async => InviteResult(inviteCode: '04821', expiresAt: DateTime.now()),
    );

    await tester.enterText(find.byKey(const Key('inviteeLabelField')), "Alex's phone");
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('generateButton')));
    await tester.pumpAndSettle();

    final Finder copyOption = find.byKey(const Key('copyCodeOption'));
    expect(find.descendant(of: copyOption, matching: find.byIcon(Icons.copy_outlined)), findsOneWidget);

    await tester.tap(copyOption);
    await tester.pumpAndSettle();

    expect(find.descendant(of: copyOption, matching: find.byIcon(Icons.check)), findsOneWidget);
    expect(find.descendant(of: copyOption, matching: find.text('Copied')), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(find.descendant(of: copyOption, matching: find.byIcon(Icons.copy_outlined)), findsOneWidget);
    expect(find.descendant(of: copyOption, matching: find.text('Copy code')), findsOneWidget);
  });
}
