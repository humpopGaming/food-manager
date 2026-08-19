import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/shopping_item.dart';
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

/// Leaves `fetchVoiceLinkStatus` pending until the test explicitly resolves
/// [pending], so the loading state can be observed before it settles — same
/// seam `shopping_list_page_alexa_option_designate_test.dart` uses.
class _ControlledHouseholdRepository extends HouseholdRepository {
  Completer<VoiceLinkStatus>? pending;
  int fetchCalls = 0;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) {
    fetchCalls++;
    pending = Completer<VoiceLinkStatus>();
    return pending!.future;
  }
}

Future<ShoppingList> _createSharedListWithItem(AppServices services) async {
  final ShoppingList list = await services.listRepository.create('Hardware Store');
  await services.listRepository.setHouseholdId(list.id, 'household-1', null);
  await services.shoppingListRepositoryFor(list).add(
        ShoppingItem(
          id: '',
          name: 'Nails',
          categoryId: '00000000-0000-0000-0000-000000000000',
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        ),
      );
  return services.listRepository.getById(list.id);
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets(
    'local items render immediately, then a spinner appears and is replaced by a failure icon when offline',
    (tester) async {
      final _ControlledHouseholdRepository householdRepository = _ControlledHouseholdRepository();
      final AppServices services = AppServices(
        googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
        householdRepositoryOverride: householdRepository,
      );
      final ShoppingList list = await tester.runAsync(() => _createSharedListWithItem(services)) as ShoppingList;

      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

      // Local data rendered even though the voice-link fetch is still pending (FR-001).
      expect(find.text('Nails'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(householdRepository.fetchCalls, 1);

      await tester.runAsync(() async {
        householdRepository.pending!.completeError(const SocketException('offline'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      // Spinner replaced by the failure icon; list stays fully usable (SC-002).
      expect(find.byIcon(Icons.sync_problem), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Nails'), findsOneWidget);
    },
  );
}
