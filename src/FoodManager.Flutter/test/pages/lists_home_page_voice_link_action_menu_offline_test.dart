import 'dart:io';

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

class _ThrowingHouseholdRepository extends HouseholdRepository {
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    throw const SocketException('offline');
  }
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
}

void main() {
  setUp(createTempDocumentsDir);

  // Lives alone in its own file (see test_support.dart's settleRealIO note)
  // since it drives an interaction, not just the initial pump.
  testWidgets(
    'the Edit List sheet still opens when the Alexa-status refresh fails offline (FR-028)',
    (tester) async {
      final AppServices services = AppServices(
        googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
        householdRepositoryOverride: _ThrowingHouseholdRepository(),
      );
      await tester.runAsync(() async {
        final dynamic created = await services.listRepository.create('Hardware Store');
        await services.listRepository.setHouseholdId(created.id as String, 'household-1', null);
      });

      await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

      await _doubleTap(tester, find.text('Hardware Store'));
      await settleRealIO(tester);

      // Opened promptly (no indefinite hang), defaulting to "not connected" and
      // leaving unrelated actions available.
      final Switch toggle = tester.widget(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      expect(toggle.value, isFalse);
      expect(find.byKey(const Key('fm-edit-list-duplicate')), findsOneWidget);
      expect(find.byKey(const Key('fm-edit-list-share')), findsOneWidget);
    },
  );
}
