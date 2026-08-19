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

/// Fails the first call, succeeds every call after — lets a single test
/// exercise Retry going from failed back to settled.
class _FlakyHouseholdRepository extends HouseholdRepository {
  int fetchCalls = 0;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    fetchCalls++;
    if (fetchCalls == 1) {
      throw const SocketException('offline');
    }
    return VoiceLinkStatus(
      email: 'alice@example.com',
      name: 'Alice',
      designatedHouseholdId: null,
      designatedListName: null,
      alexaLinked: true,
    );
  }
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets(
    'Retry re-attempts only the voice-link fetch, not the whole list load (FR-007, FR-008)',
    (tester) async {
      final _FlakyHouseholdRepository householdRepository = _FlakyHouseholdRepository();
      final AppServices services = AppServices(
        googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
        householdRepositoryOverride: householdRepository,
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
      expect(householdRepository.fetchCalls, 1);

      await tester.tap(find.byIcon(Icons.sync_problem));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Dialog closed; the retried fetch is already in flight/settled by
      // this point since the fake resolves immediately — assert the second
      // attempt happened and the list content is untouched.
      expect(find.text("Couldn't check voice-link status"), findsNothing);
      await settleRealIO(tester);

      expect(householdRepository.fetchCalls, 2);
      expect(find.byIcon(Icons.sync_problem), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(list.name), findsOneWidget);
    },
  );
}
