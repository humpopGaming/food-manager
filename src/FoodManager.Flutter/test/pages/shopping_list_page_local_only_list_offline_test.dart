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

  // spec 012 (FR-028, SC-002): the single AlexaConnectionService refresh may fail offline, but with
  // no prior known status the page shows no spinner and no "couldn't refresh" affordance — the list
  // itself stays fully usable regardless.
  testWidgets(
    'an offline Alexa-status refresh shows no indicator and never blocks the list',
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

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byIcon(Icons.sync_problem), findsNothing);
      // The page rendered at all (its static "My Lists" app bar title —
      // STITCH-HANDOVER.md §2.1 — proves the list stayed usable, not the
      // list's own name).
      expect(find.widgetWithText(AppBar, 'My Lists'), findsOneWidget);
    },
  );
}
