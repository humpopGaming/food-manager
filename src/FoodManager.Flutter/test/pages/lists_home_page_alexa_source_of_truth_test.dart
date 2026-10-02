import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';

import '../test_support.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  GoogleAccount? _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  GoogleAccount? get currentAccount => _current;
  @override
  Future<GoogleAccount?> signIn() async => _current;
  @override
  Future<void> signOut() async => _current = null;
  @override
  Future<String?> idToken() async => 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

/// Re-points the designation in memory; a drawer re-point must NOT re-link.
class _FakeHousehold extends HouseholdRepository {
  String? designated;
  int designateCalls = 0;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
        email: 'alice@example.com', name: 'Alice', designatedHouseholdId: designated,
        designatedListName: designated == null ? null : 'Other',
        alexaLinked: true, signedIn: true,
      );

  @override
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    designateCalls++;
    designated = 'h-$listId';
    return designated!;
  }
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('toggling the Alexa switch on re-points via designate (no re-link) and updates from the notifier', (tester) async {
    final household = _FakeHousehold()..designated = 'some-other-household';
    final services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      householdRepositoryOverride: household,
    );
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));
    // The drawer opens synchronously from the cached single source of truth (spec 012 follow-up);
    // in a fresh test there is no cache, so prime it the way the app's background refresh would.
    await tester.runAsync(() => services.alexaConnectionService.refresh());
    await tester.pump();

    await _doubleTap(tester, find.text('My List'));
    await settleRealIO(tester);
    // Another list is designated → the toggle starts off.
    final Switch toggleBefore = tester.widget(find.byKey(const Key('fm-edit-list-alexa-toggle')));
    expect(toggleBefore.value, isFalse);

    await tester.ensureVisible(find.byKey(const Key('fm-edit-list-alexa-toggle')));
    await tester.tap(find.byKey(const Key('fm-edit-list-alexa-toggle')));
    await settleRealIO(tester);

    expect(household.designateCalls, 1);
    // The single notifier now reflects the re-point — no separate fetch, no re-link.
    expect(services.alexaConnectionService.status.value!.designatedHouseholdId, startsWith('h-'));
  });
}
