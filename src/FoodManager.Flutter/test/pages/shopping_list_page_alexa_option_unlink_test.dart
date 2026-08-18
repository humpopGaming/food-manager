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
  Future<void> signOut() async {
    _current = null;
  }

  @override
  Future<String?> idToken() async => 'fake-id-token';

  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

/// Overrides only the network-calling methods, same seam
/// `settings_page_test.dart` uses, so this stays a widget test (no real
/// `HttpClient` round trip).
class _FakeHouseholdRepository extends HouseholdRepository {
  _FakeHouseholdRepository({required this.status});

  VoiceLinkStatus status;
  bool unlinkCalled = false;

  @override
  Future<void> unlinkVoiceList(String googleIdToken) async {
    unlinkCalled = true;
  }

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => status;

  @override
  Future<void> disconnectAlexa(String googleIdToken) async {}
}

Future<void> _openOverflowMenu(WidgetTester tester) async {
  await tester.tap(find.byType(PopupMenuButton<int>));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300)); // popup menu open animation
}

void main() {
  setUp(createTempDocumentsDir);

  // Lives alone in its own file (see test_support.dart's settleRealIO note)
  // since it drives an interaction, not just the initial pump.
  testWidgets(
    'shows "Unlink Alexa voice list" when this list is already designated, and tapping it unlinks',
    (tester) async {
      final _FakeHouseholdRepository householdRepository = _FakeHouseholdRepository(
        status: VoiceLinkStatus(
          email: 'alice@example.com',
          name: 'Alice',
          designatedHouseholdId: 'household-1',
          designatedListName: 'Hardware Store',
          alexaLinked: true,
        ),
      );
      final AppServices services = AppServices(
        googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice')),
        ),
        householdRepositoryOverride: householdRepository,
      );
      final ShoppingList list = await tester.runAsync(() async {
        final ShoppingList created = await services.listRepository.create('Hardware Store');
        await services.listRepository.setHouseholdId(created.id, 'household-1', null);
        return services.listRepository.getById(created.id);
      }) as ShoppingList;

      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
      await settleRealIO(tester); // let _load() fully resolve before asserting
      await _openOverflowMenu(tester);

      expect(find.text('Unlink Alexa voice list'), findsOneWidget);

      await tester.tap(find.text('Unlink Alexa voice list'));
      await settleRealIO(tester);

      expect(householdRepository.unlinkCalled, isTrue);
      expect(find.textContaining('is no longer your Alexa voice list'), findsOneWidget);

      await _openOverflowMenu(tester);
      expect(find.text('Set as Alexa voice list'), findsOneWidget);
    },
  );
}
