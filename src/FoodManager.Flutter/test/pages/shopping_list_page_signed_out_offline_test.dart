import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/connectivity_service.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/signed_in_account_store.dart';

import '../test_support.dart';

/// Regression guard for spec 030 (local-first, Constitution IV): with no account and no
/// connection, the shopping list still works completely and the new sign-in code is never
/// reached. Signing in is optional and lives off the list path.
class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

class _OfflineProbe implements ConnectivityProbe {
  @override
  Future<bool> isOnline() async => false;

  @override
  Stream<bool> onChange() => const Stream<bool>.empty();
}

class _OfflineHousehold extends HouseholdRepository {
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => throw const SocketException('offline');
}

class _CountingAuthApi extends AuthApi {
  _CountingAuthApi() : super(baseUrl: 'http://127.0.0.1:1');
  int calls = 0;

  @override
  Future<int> emailStart({required String email, required String requestId}) async {
    calls++;
    throw const AuthOfflineException();
  }

  @override
  Future<SignInResult> emailVerify({required String email, required String code, required String deviceId}) async {
    calls++;
    throw const AuthOfflineException();
  }

  @override
  Future<SignInResult> signInWithGoogle({required String idToken, required String deviceId}) async {
    calls++;
    throw const AuthOfflineException();
  }

  @override
  Future<List<SignInMethodInfo>> listMethods({required String sessionToken}) async {
    calls++;
    throw const AuthOfflineException();
  }
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('signed out and offline: add, Strike-through and Delete of Items work and no auth call is made',
      (tester) async {
    final _CountingAuthApi authApi = _CountingAuthApi();
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(
        embedder: _NullEmbedder(),
        householdRepositoryOverride: _OfflineHousehold(),
        connectivityService: ConnectivityService(probe: _OfflineProbe()),
        authService: AuthService(
          api: authApi,
          sessionTokenStore: SessionTokenStore(store: _MemSecure()),
          accountStore: SignedInAccountStore(),
          deviceId: () async => 'device-1',
        ),
      );
      list = (await services.listRepository.getAllOrdered()).first;
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    // Add
    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Milk');
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
    await tester.pump();
    await settleRealIO(tester);
    List<ShoppingItem> items = (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    expect(items.map((ShoppingItem i) => i.name), contains('Milk'));

    // Strike-through (a single tap on the name)
    await tester.tap(find.text('Milk', findRichText: true));
    await settleRealIO(tester);
    items = (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    expect(items.firstWhere((ShoppingItem i) => i.name == 'Milk').isStruck, isTrue);

    // Delete (double-tap opens the edit sheet, whose footer deletes the Item)
    await tester.tap(find.text('Milk', findRichText: true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Milk', findRichText: true));
    await settleRealIO(tester);
    await tester.ensureVisible(find.text('Delete Item'));
    await tester.tap(find.text('Delete Item'));
    await settleRealIO(tester);
    items = (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    expect(items.any((ShoppingItem i) => i.name == 'Milk'), isFalse);

    // The whole time: nothing reached the sign-in API, and nothing says the list is unavailable.
    expect(authApi.calls, 0);
    expect(services.authService.account.value, isNull);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    services.categorisationOutcomeTracker.dispose();
  });
}

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String k) async => v[k];
  @override
  Future<void> write(String k, String value) async => v[k] = value;
  @override
  Future<void> delete(String k) async => v.remove(k);
}
