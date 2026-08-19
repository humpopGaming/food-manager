import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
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

class _CountingHouseholdRepository extends HouseholdRepository {
  int fetchCalls = 0;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    fetchCalls++;
    throw const SocketException('offline');
  }
}

void main() {
  setUp(createTempDocumentsDir);

  // Regression coverage (FR-011): a list that has never been shared/voice-linked
  // has no `householdId`, so it must never touch the network at all — the
  // AppBar shows neither the loading spinner nor the failure icon.
  testWidgets(
    'a local-only list never calls fetchVoiceLinkStatus and shows no voice-link indicator, even offline',
    (tester) async {
      final _CountingHouseholdRepository householdRepository = _CountingHouseholdRepository();
      final AppServices services = AppServices(
        googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
        householdRepositoryOverride: householdRepository,
      );
      final ShoppingList list =
          await tester.runAsync(() => services.listRepository.create('Hardware Store')) as ShoppingList;

      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
      await settleRealIO(tester);

      expect(householdRepository.fetchCalls, 0);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byIcon(Icons.sync_problem), findsNothing);
    },
  );
}
