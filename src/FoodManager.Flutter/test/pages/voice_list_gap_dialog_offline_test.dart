import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/voice_list_gap_dialog.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';

import '../test_support.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  final GoogleAccount _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  GoogleAccount? get currentAccount => _current;
  @override
  Future<GoogleAccount?> signIn() async => _current;
  @override
  Future<void> signOut() async {}
  @override
  Future<String?> idToken() async => 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

/// Alexa is linked to a household ("h-old") that no list on this phone is bound to, until the
/// user designates a list here.
class _FakeHouseholdRepository extends HouseholdRepository {
  bool designated = false;
  String? designatedListId;
  bool noVoiceList = false;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    final bool gap = !designated && !noVoiceList;
    return VoiceLinkStatus(
      email: 'alice@example.com',
      name: 'Alice',
      designatedHouseholdId: gap ? 'h-old' : null,
      designatedListName: gap ? 'Weekly shop' : null,
      alexaLinked: true,
      signedIn: true,
    );
  }

  @override
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    throw const SocketException('offline');
  }
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('offline: the dialog stays, says why, and offers Try again', (tester) async {
    final _FakeHouseholdRepository household = _FakeHouseholdRepository();
    final AppServices services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      householdRepositoryOverride: household,
    );
    await tester.runAsync(() => services.listRepository.create('Groceries'));
    final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
    final VoiceListGapPrompter prompter = VoiceListGapPrompter(services: services, navigatorKey: navKey);
    addTearDown(prompter.dispose);

    await pumpWithRealIO(
      tester,
      MaterialApp(navigatorKey: navKey, home: const Scaffold(body: Text('some other page'))),
    );
    await tester.runAsync(() async {
      prompter.start();
      await services.alexaConnectionService.refresh();
    });
    // Wait for each step's real I/O rather than a fixed time: a fixed count was too short on CI.
    await settleRealIOUntil(tester, () => find.byKey(const Key('voice-list-gap-choose')).evaluate().isNotEmpty);

    await tester.tap(find.byKey(const Key('voice-list-gap-choose')));
    await settleRealIOUntil(tester, () => find.text('Choose a list for Alexa').evaluate().isNotEmpty);
    expect(find.text('Choose a list for Alexa'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Groceries'));
    await settleRealIOUntil(tester, () => find.byKey(const Key('voice-list-gap-error')).evaluate().isNotEmpty);

    expect(find.byKey(const Key('voice-list-gap-error')), findsOneWidget);
    expect(find.textContaining("Can't reach the Food Manager server"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byKey(const Key('voice-list-gap-message')), findsOneWidget);
  });
}
