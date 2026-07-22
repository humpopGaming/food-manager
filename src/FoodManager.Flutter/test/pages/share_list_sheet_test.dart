import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/share_list_sheet.dart';
import 'package:food_manager/services/invite_service.dart';

void main() {
  Future<void> pumpSheet(
    WidgetTester tester, {
    required Future<InviteResult> Function() generateInvite,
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

  testWidgets('tapping Share list calls generateInvite() and displays the returned invite code', (tester) async {
    bool called = false;
    final expiresAt = DateTime.now().add(const Duration(hours: 1));

    await pumpSheet(
      tester,
      generateInvite: () async {
        called = true;
        return InviteResult(inviteCode: '04821', expiresAt: expiresAt);
      },
    );

    expect(called, isTrue);
    expect(find.text('04821'), findsOneWidget);
  });

  testWidgets('shows an error message when generateInvite() fails', (tester) async {
    await pumpSheet(
      tester,
      generateInvite: () async => throw Exception('network down'),
    );

    expect(find.textContaining('try again'), findsOneWidget);
  });
}
