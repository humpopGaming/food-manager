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

class _ThrowingHouseholdRepository extends HouseholdRepository {
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    throw const SocketException('offline');
  }
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets(
    'tapping the failure icon shows a friendly connection-error dialog with OK and Retry (FR-006, FR-007)',
    (tester) async {
      final AppServices services = AppServices(
        googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
        householdRepositoryOverride: _ThrowingHouseholdRepository(),
      );
      late final ShoppingList list;
      await tester.runAsync(() async {
        final ShoppingList created = await services.listRepository.create('Hardware Store');
        await services.listRepository.setHouseholdId(created.id, 'household-1', null);
        list = await services.listRepository.getById(created.id);
      });

      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
      await settleRealIO(tester);

      expect(find.byIcon(Icons.sync_problem), findsOneWidget);

      await tester.tap(find.byIcon(Icons.sync_problem));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300)); // dialog open animation

      expect(find.text("Couldn't check voice-link status"), findsOneWidget);
      expect(find.textContaining('connection problem'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'OK'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
    },
  );
}
