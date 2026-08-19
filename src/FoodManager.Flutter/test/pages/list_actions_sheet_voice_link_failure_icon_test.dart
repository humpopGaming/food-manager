import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/list_actions_sheet.dart';
import 'package:food_manager/services/invite_service.dart';
import 'package:food_manager/services/list_repository.dart' show DuplicateListMode;

Future<void> _pumpSheet(
  WidgetTester tester, {
  bool isDesignatedVoiceList = false,
  bool voiceLinkFetchFailed = false,
  Future<void> Function()? designateVoiceList,
  Future<void> Function()? unlinkVoiceList,
  Future<void> Function()? retryVoiceLinkStatus,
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
              isSignedIn: true,
              isDesignatedVoiceList: isDesignatedVoiceList,
              voiceLinkFetchFailed: voiceLinkFetchFailed,
              rename: (String _) async {},
              generateInvite: (String _) async => InviteResult(inviteCode: '00000', expiresAt: DateTime.now()),
              delete: () async {},
              duplicate: (DuplicateListMode _) async {},
              designateVoiceList: designateVoiceList,
              unlinkVoiceList: unlinkVoiceList,
              retryVoiceLinkStatus: retryVoiceLinkStatus,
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
  testWidgets(
    'the voice-link row shows a trailing failure icon instead of its normal state (FR-010)',
    (tester) async {
      await _pumpSheet(tester, voiceLinkFetchFailed: true);

      expect(find.text('Set as Alexa voice list'), findsOneWidget);
      expect(find.byIcon(Icons.sync_problem), findsOneWidget);
    },
  );

  testWidgets(
    'tapping the failed voice-link row opens the failure dialog instead of designating/unlinking',
    (tester) async {
      bool designateCalled = false;
      await _pumpSheet(
        tester,
        voiceLinkFetchFailed: true,
        designateVoiceList: () async => designateCalled = true,
      );

      await tester.tap(find.text('Set as Alexa voice list'));
      await tester.pumpAndSettle();

      expect(designateCalled, isFalse);
      expect(find.text("Couldn't check voice-link status"), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'OK'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
    },
  );

  testWidgets(
    'OK on the failure dialog hides the icon; the row goes inert until the sheet reopens',
    (tester) async {
      await _pumpSheet(tester, voiceLinkFetchFailed: true);

      await tester.tap(find.byIcon(Icons.sync_problem));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'OK'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.sync_problem), findsNothing);
      expect(find.text('Set as Alexa voice list'), findsNothing);
    },
  );

  testWidgets(
    'Retry closes the sheet with a sentinel the caller uses to re-run the fetch (FR-010)',
    (tester) async {
      bool retried = false;
      await _pumpSheet(
        tester,
        voiceLinkFetchFailed: true,
        retryVoiceLinkStatus: () async => retried = true,
      );

      await tester.tap(find.byIcon(Icons.sync_problem));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(retried, isTrue);
      expect(find.byType(TextField), findsNothing); // whole sheet closed
    },
  );
}
