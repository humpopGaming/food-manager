import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';

import '../test_support.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  GoogleAccount? _current;
  GoogleAccount? sessionToRestore;
  @override
  GoogleAccount? get currentAccount => _current;
  @override
  Future<GoogleAccount?> signIn() async => _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  Future<void> signOut() async => _current = null;
  @override
  Future<String?> idToken() async => 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _current = sessionToRestore;
}

/// Not linked — the account has no Alexa connection.
class _NotLinkedHousehold extends HouseholdRepository {
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
        email: '', name: '', designatedHouseholdId: null, designatedListName: null, alexaLinked: false,
      );
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
}

void main() {
  setUp(createTempDocumentsDir);

  // spec 012 (FR-024, T043): a not-connected list's Edit List sheet shows the Alexa toggle off.
  testWidgets('double-tapping a not-connected list shows the Alexa toggle off', (tester) async {
    final services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      householdRepositoryOverride: _NotLinkedHousehold(),
    );
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    await _doubleTap(tester, find.text('My List'));
    await settleRealIO(tester);

    final Switch toggle = tester.widget(find.byKey(const Key('fm-edit-list-alexa-toggle')));
    expect(toggle.value, isFalse);
  });

  testWidgets('tapping the Alexa toggle while not connected opens the connect flow', (tester) async {
    final services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      householdRepositoryOverride: _NotLinkedHousehold(),
    );
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    await _doubleTap(tester, find.text('My List'));
    await settleRealIO(tester);
    await tester.ensureVisible(find.byKey(const Key('fm-edit-list-alexa-toggle')));
    await tester.tap(find.byKey(const Key('fm-edit-list-alexa-toggle')));
    await settleRealIO(tester);

    expect(find.text('Connect Food Manager to Alexa'), findsOneWidget);
  });
}
