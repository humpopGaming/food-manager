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

  Future<void> enterCode(WidgetTester tester, String code) async {
    // Entering a full 5-digit string into the first box exercises the
    // FmJoinSharedListSheet's paste-fills-all-boxes handling.
    await tester.enterText(find.byKey(const Key('fm-join-shared-list-field-0')), code);
    await tester.pump();
  }

  Future<void> tapJoin(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('fm-join-shared-list-button')));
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

    await enterCode(tester, '04821');
    await tapJoin(tester);

    expect(redeemCalled, isTrue);
    expect(find.textContaining("joined the shared list"), findsOneWidget);
  });

  testWidgets('an already-used code shows a distinct error message', (tester) async {
    await pumpSheet(
      tester,
      redeemInvite: (code) async => throw RedeemException(RedeemFailureReason.alreadyRedeemed),
    );

    await enterCode(tester, '04821');
    await tapJoin(tester);

    expect(find.textContaining('already been used'), findsOneWidget);
  });

  testWidgets('an expired code shows a distinct error message', (tester) async {
    await pumpSheet(
      tester,
      redeemInvite: (code) async => throw RedeemException(RedeemFailureReason.expired),
    );

    await enterCode(tester, '04821');
    await tapJoin(tester);

    expect(find.textContaining('expired'), findsOneWidget);
  });

  testWidgets('an unrecognized code shows a distinct error message', (tester) async {
    await pumpSheet(
      tester,
      redeemInvite: (code) async => throw RedeemException(RedeemFailureReason.notFound),
    );

    await enterCode(tester, '04821');
    await tapJoin(tester);

    expect(find.textContaining("couldn't find"), findsOneWidget);
  });
}
