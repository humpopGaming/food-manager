import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/join_household_sheet.dart';
import 'package:food_manager/services/invite_service.dart';

void main() {
  Future<void> pumpSheet(
    WidgetTester tester, {
    required Future<RedeemResult> Function(String code) redeemInvite,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showJoinHouseholdSheet(context, redeemInvite: redeemInvite),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('entering a code and tapping Join redeems it immediately (no destructive confirmation)', (tester) async {
    bool redeemCalled = false;

    await pumpSheet(
      tester,
      redeemInvite: (code) async {
        redeemCalled = true;
        return RedeemResult(householdId: 'h1', listId: 'list-1');
      },
    );

    await tester.enterText(find.byType(TextField), '04821');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Join'));
    await tester.pumpAndSettle();

    expect(redeemCalled, isTrue);
    expect(find.textContaining("joined the shared list"), findsOneWidget);
  });

  testWidgets('an already-used code shows a distinct error message', (tester) async {
    await pumpSheet(
      tester,
      redeemInvite: (code) async => throw RedeemException(RedeemFailureReason.alreadyRedeemed),
    );

    await tester.enterText(find.byType(TextField), '04821');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Join'));
    await tester.pumpAndSettle();

    expect(find.textContaining('already been used'), findsOneWidget);
  });

  testWidgets('an expired code shows a distinct error message', (tester) async {
    await pumpSheet(
      tester,
      redeemInvite: (code) async => throw RedeemException(RedeemFailureReason.expired),
    );

    await tester.enterText(find.byType(TextField), '04821');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Join'));
    await tester.pumpAndSettle();

    expect(find.textContaining('expired'), findsOneWidget);
  });

  testWidgets('an unrecognized code shows a distinct error message', (tester) async {
    await pumpSheet(
      tester,
      redeemInvite: (code) async => throw RedeemException(RedeemFailureReason.notFound),
    );

    await tester.enterText(find.byType(TextField), '04821');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Join'));
    await tester.pumpAndSettle();

    expect(find.textContaining("couldn't find"), findsOneWidget);
  });
}
