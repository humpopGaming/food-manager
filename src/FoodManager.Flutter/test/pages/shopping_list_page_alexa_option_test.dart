import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';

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

Future<void> _openOverflowMenu(WidgetTester tester) async {
  await tester.tap(find.byType(PopupMenuButton<int>));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300)); // popup menu open animation
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('signed-out owner does not see an Alexa voice-list option', (tester) async {
    final AppServices services = AppServices(googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()));
    final ShoppingList list = await tester.runAsync(() => services.listRepository.create('Hardware Store'))
        as ShoppingList;

    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
    await settleRealIO(tester); // let _load()'s (now longer) async chain fully resolve before asserting
    await _openOverflowMenu(tester);

    expect(find.text('Set as Alexa voice list'), findsNothing);
    expect(find.text('Unlink Alexa voice list'), findsNothing);
    expect(find.text('Delete list'), findsOneWidget);
  });
}
