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

/// Linked, no list chosen yet — until [designateVoiceList] re-points it to this list.
class _FakeHouseholdRepository extends HouseholdRepository {
  String? designatedListId;
  String? _designatedHouseholdId;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
        email: 'alice@example.com', name: 'Alice',
        designatedHouseholdId: _designatedHouseholdId, designatedListName: _designatedHouseholdId == null ? null : 'Hardware Store',
        designatedListId: _designatedHouseholdId, alexaLinked: true, signedIn: true,
      );

  @override
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    designatedListId = listId;
    _designatedHouseholdId = 'household-999';
    return 'household-999';
  }
}

Future<void> _openOverflowMenu(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets(
    'a linked owner sees "Use this list for Alexa" and tapping it re-points the designation',
    (tester) async {
      final _FakeHouseholdRepository householdRepository = _FakeHouseholdRepository();
      final AppServices services = AppServices(
        googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
        householdRepositoryOverride: householdRepository,
      );
      final ShoppingList list = await tester.runAsync(() => services.listRepository.create('Hardware Store'))
          as ShoppingList;

      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
      await settleRealIO(tester);
      await _openOverflowMenu(tester);
      expect(find.text('Use this list for Alexa'), findsOneWidget);

      await tester.tap(find.text('Use this list for Alexa'));
      await settleRealIO(tester);

      expect(householdRepository.designatedListId, list.id);
      expect(find.textContaining('is now your Alexa voice list'), findsOneWidget);
    },
  );
}
