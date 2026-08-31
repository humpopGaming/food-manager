import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/pages/alexa_reconciliation_card.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/alexa_link_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGoogle implements GoogleAuthClient {
  GoogleAccount? account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  GoogleAccount? get currentAccount => account;
  @override
  Future<GoogleAccount?> signIn() async => account;
  @override
  Future<void> signOut() async => account = null;
  @override
  Future<String?> idToken() async => 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => account;
}

class _FakeHousehold extends HouseholdRepository {
  final List<String> createdNonces = <String>[];
  final List<LinkStatusResult> queue = <LinkStatusResult>[];
  VoiceLinkStatus status = VoiceLinkStatus(
      email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null, designatedListName: null,
      alexaLinked: true, signedIn: true);
  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => status;
  @override
  Future<void> createConnectAttempt({required String nonce, required String codeChallenge, required String deviceId, String? originatingListId, String? originatingListName, String? initiatingGoogleSubject}) async => createdNonces.add(nonce);
  @override
  Future<LinkStatusResult> linkStatus({String? nonce, String? code, String? codeVerifier, String? googleIdToken}) async =>
      queue.isEmpty ? LinkStatusResult(status: 'pending') : queue.removeAt(0);
}

class _Sink implements AnalyticsSink {
  final List<({String name, Map<String, Object?> params})> events = <({String name, Map<String, Object?> params})>[];
  @override
  Future<void> logEvent(String name, Map<String, Object?> p) async => events.add((name: name, params: p));
  @override
  Future<void> setCollectionEnabled(bool e) async {}
}

class _MapSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String k) async => v[k];
  @override
  Future<void> write(String k, String val) async => v[k] = val;
  @override
  Future<void> delete(String k) async => v.remove(k);
}

class _NoopLauncher implements UrlLauncher {
  @override
  Future<bool> launch(Uri url) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<(AlexaConnectionService, _FakeHousehold, _Sink, SessionTokenStore)> raiseReconciliation() async {
    final house = _FakeHousehold();
    final sink = _Sink();
    final store = SessionTokenStore(store: _MapSecure());
    final svc = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: store,
      analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
      googleSignInService: GoogleSignInService(client: _FakeGoogle()),
      linkService: AlexaLinkService(launcher: _NoopLauncher(), random: Random(1)),
    );
    await svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    final nonce = house.createdNonces.single;
    house.queue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok-b', identityChanged: true, previousGoogleSubject: 'alice@example.com'));
    await svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));
    expect(svc.flow.value.state, ConnectFlowState.needsReconciliation);
    return (svc, house, sink, store);
  }

  Future<(AlexaConnectionService, _FakeHousehold, _Sink, SessionTokenStore)> raiseHardReconciliation() async {
    final house = _FakeHousehold();
    final sink = _Sink();
    final store = SessionTokenStore(store: _MapSecure());
    final svc = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: store,
      analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
      googleSignInService: GoogleSignInService(client: _FakeGoogle()),
      linkService: AlexaLinkService(launcher: _NoopLauncher(), random: Random(1)),
    );
    // The device is signed in and refreshed as alice — so status.value.email holds the *initiating*
    // identity, the exact condition that made the card mislabel it as the "linked as" account.
    house.status = VoiceLinkStatus(
        email: 'alice@example.com', name: 'Alice', designatedHouseholdId: null, designatedListName: null,
        alexaLinked: false, signedIn: true);
    await svc.refresh();
    await svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    final nonce = house.createdNonces.single;
    // Server hard 409: identity_mismatch, no session token, discloses nothing about the peer.
    house.queue.add(LinkStatusResult(status: 'identity_mismatch', identityChanged: true));
    await svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));
    expect(svc.flow.value.state, ConnectFlowState.needsReconciliation);
    expect(svc.lastMismatchWasHardRejection, isTrue);
    return (svc, house, sink, store);
  }

  testWidgets('hard 409: card does NOT name the initiating account as the linked-as one', (tester) async {
    final (svc, _, _, _) = await raiseHardReconciliation();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AlexaReconciliationCard(connectionService: svc))));

    // The body must not claim Alexa was "linked as alice@example.com" (the user's own account).
    expect(find.textContaining('linked as alice@example.com'), findsNothing);
    expect(find.textContaining('linked as a different account'), findsOneWidget);
    // Generic adopt-button wording — never "Use alice@example.com on this device".
    expect(find.text('Use the new account on this device'), findsOneWidget);
    expect(find.textContaining('Use alice@example.com on this device'), findsNothing);
  });

  testWidgets('names both accounts and offers both branches', (tester) async {
    final (svc, _, _, _) = await raiseReconciliation();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AlexaReconciliationCard(connectionService: svc))));

    expect(find.textContaining('alice@example.com'), findsWidgets);
    expect(find.textContaining('bob@example.com'), findsWidgets);
    expect(find.byKey(const Key('reconcile-adopt')), findsOneWidget);
    expect(find.byKey(const Key('reconcile-relink')), findsOneWidget);
  });

  testWidgets('"use B on this device" adopts B and leaves a consistent state', (tester) async {
    final (svc, _, sink, store) = await raiseReconciliation();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AlexaReconciliationCard(connectionService: svc))));

    await tester.tap(find.byKey(const Key('reconcile-adopt')));
    await tester.pumpAndSettle();

    expect(svc.flow.value.state, ConnectFlowState.succeeded);
    expect(await store.readSessionToken(), 'tok-b');
    final resolved = sink.events.firstWhere((e) => e.name == 'alexa_reconciliation_resolved');
    expect(resolved.params['choice'], 'adopt_new');
  });

  testWidgets('"re-link as A" discards B\'s token and restarts the flow', (tester) async {
    final (svc, house, sink, store) = await raiseReconciliation();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AlexaReconciliationCard(connectionService: svc))));

    await tester.tap(find.byKey(const Key('reconcile-relink')));
    await tester.pumpAndSettle();

    expect(await store.readSessionToken(), isNull);
    expect(house.createdNonces.length, greaterThanOrEqualTo(2));
    final resolved = sink.events.firstWhere((e) => e.name == 'alexa_reconciliation_resolved');
    expect(resolved.params['choice'], 'relink_current');
  });
}
