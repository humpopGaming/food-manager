import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/connectivity_service.dart';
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

class _OfflineHouseholdRepository extends HouseholdRepository {
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async =>
      throw const SocketException('offline');
}

class _OfflineProbe implements ConnectivityProbe {
  @override
  Future<bool> isOnline() async => false;
  @override
  Stream<bool> onChange() => const Stream<bool>.empty();
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('offline + never connected → the sheet shows "No network connection" under the Alexa toggle',
      (tester) async {
    final AppServices services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      householdRepositoryOverride: _OfflineHouseholdRepository(),
      connectivityService: ConnectivityService(probe: _OfflineProbe()),
    );
    await tester.runAsync(() async {
      await services.listRepository.create('Hardware Store');
    });

    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    await _doubleTap(tester, find.text('Hardware Store'));
    await settleRealIO(tester);

    expect(find.byKey(const Key('fm-edit-list-alexa-toggle')), findsOneWidget);
    expect(find.text('No network connection'), findsOneWidget);
    expect(find.textContaining("Couldn't refresh"), findsNothing);
  });
}
