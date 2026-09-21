import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/settings_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  _FakeGoogleAuthClient({GoogleAccount? initialAccount}) : _current = initialAccount;

  GoogleAccount? _current;

  @override
  GoogleAccount? get currentAccount => _current;

  @override
  Future<GoogleAccount?> signIn() async {
    _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
    return _current;
  }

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

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
      appName: 'Food Manager',
      packageName: 'com.foodmanager.app',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  // spec 012 (FR-028): an offline Alexa-status refresh degrades gracefully — the page still
  // renders, the known Google account still shows, and nothing hangs.
  testWidgets(
    'an offline Alexa-status refresh does not hang the page and keeps the account visible',
    (tester) async {
      final AppServices services = AppServices(
        googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice')),
        ),
        householdRepositoryOverride: _ThrowingHouseholdRepository(),
      );

      await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('alice@example.com'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Connect to Alexa'), 300.0, scrollable: find.byType(Scrollable).first);
      expect(find.text('Connect to Alexa'), findsOneWidget);
    },
  );
}
