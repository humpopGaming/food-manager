import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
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

/// The Alexa-status fetch never completes — a slow / unreachable server on a cold open with
/// no cached status. The drawer must not wait on it.
class _HangingHouseholdRepository extends HouseholdRepository {
  final Completer<VoiceLinkStatus> _never = Completer<VoiceLinkStatus>();
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) => _never.future;
}

class _FakeProbe implements ConnectivityProbe {
  @override
  Future<bool> isOnline() async => true;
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

  testWidgets('double-tap opens the Edit List sheet without waiting on a stalled Alexa-status refresh',
      (tester) async {
    final AppServices services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      householdRepositoryOverride: _HangingHouseholdRepository(),
      connectivityService: ConnectivityService(probe: _FakeProbe()),
    );
    await tester.runAsync(() async {
      await services.listRepository.create('Hardware Store');
    });

    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    await _doubleTap(tester, find.text('Hardware Store'));
    await settleRealIO(tester);

    // The sheet is up despite the still-pending refresh...
    expect(find.byType(FmEditListSheet), findsOneWidget);
    expect(find.byKey(const Key('fm-edit-list-duplicate')), findsOneWidget);
    expect(find.byKey(const Key('fm-edit-list-share')), findsOneWidget);
    expect(find.byKey(const Key('fm-edit-list-alexa-toggle')), findsOneWidget);
    // ...and it never shows the old blocking "couldn't refresh / Retry" affordance.
    expect(find.textContaining("Couldn't refresh"), findsNothing);
    expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
  });
}
