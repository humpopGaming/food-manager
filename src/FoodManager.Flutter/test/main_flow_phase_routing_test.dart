import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/main.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/alexa_link_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/deep_link_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';

import 'test_support.dart';

class _NoopDeepLinks extends DeepLinkService {
  _NoopDeepLinks() : super.forTest();
  @override
  Stream<Uri> get uriLinkStream => const Stream<Uri>.empty();
  @override
  Future<Uri?> getInitialLink() async => null;
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold() : super();

  final List<String> createdNonces = <String>[];
  final List<LinkStatusResult> queue = <LinkStatusResult>[];

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
        email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
        designatedListName: null, alexaLinked: true, signedIn: true,
      );
  @override
  Future<void> createConnectAttempt(
          {required String nonce,
          required String codeChallenge,
          required String deviceId,
          String? originatingListId,
          String? originatingListName,
          String? initiatingGoogleSubject}) async =>
      createdNonces.add(nonce);
  @override
  Future<LinkStatusResult> linkStatus({String? nonce, String? code, String? codeVerifier, String? googleIdToken}) async =>
      queue.isEmpty ? LinkStatusResult(status: 'pending') : queue.removeAt(0);
}

class _NoopLauncher implements UrlLauncher {
  @override
  Future<bool> launch(Uri url) async => true;
}

void main() {
  setUp(createTempDocumentsDir);

  AlexaConnectionService buildService(_FakeHousehold house) => AlexaConnectionService(
        householdRepository: house,
        sessionTokenStore: SessionTokenStore(store: _MapSecure()),
        analytics: AnalyticsService(settingsService: SettingsService(), sink: _NullSink(), enabled: true),
        linkService: AlexaLinkService(launcher: _NoopLauncher(), random: Random(1)),
      );

  /// Drives the service to `needsReconciliation` the way a cold resume would: an attempt is
  /// pending, the foreground poll answers `identity_mismatch`.
  Future<void> resolveMismatchInBackground(AlexaConnectionService svc, _FakeHousehold house) async {
    await svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    house.queue.add(LinkStatusResult(
      status: 'identity_mismatch', identityChanged: true,
      previousGoogleSubject: 'alice@example.com', completingEmail: 'bob@example.com',
    ));
    await svc.onAppResumed();
  }

  testWidgets('a background-resolved reconciliation pushes the connect page with the reconciliation card', (tester) async {
    final house = _FakeHousehold();
    final svc = buildService(house);
    final services = AppServices(
      deepLinkService: _NoopDeepLinks(),
      householdRepositoryOverride: house,
      alexaConnectionService: svc,
    );
    await pumpWithRealIO(tester, FoodManagerApp(services: services));
    expect(find.text('That was a different account'), findsNothing);

    await resolveMismatchInBackground(svc, house);
    await tester.pumpAndSettle();

    expect(find.text('That was a different account'), findsOneWidget);
  });

  testWidgets('does not push when a connect page is already visible', (tester) async {
    final house = _FakeHousehold();
    final svc = buildService(house);
    final services = AppServices(
      deepLinkService: _NoopDeepLinks(),
      householdRepositoryOverride: house,
      alexaConnectionService: svc,
    );
    await pumpWithRealIO(tester, FoodManagerApp(services: services));

    svc.connectFlowVisible = true;
    await resolveMismatchInBackground(svc, house);
    await tester.pumpAndSettle();

    expect(find.text('That was a different account'), findsNothing);
  });

  testWidgets('only one page is pushed when several terminal transitions land in a row', (tester) async {
    final house = _FakeHousehold();
    final svc = buildService(house);
    final services = AppServices(
      deepLinkService: _NoopDeepLinks(),
      householdRepositoryOverride: house,
      alexaConnectionService: svc,
    );
    await pumpWithRealIO(tester, FoodManagerApp(services: services));

    // failed, then a fresh journey that ends in reconciliation.
    await svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    house.queue.add(LinkStatusResult(status: 'expired'));
    await svc.onAppResumed();
    await resolveMismatchInBackground(svc, house);
    await tester.pumpAndSettle();

    expect(find.text('That was a different account'), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget); // exactly one connect page on top
  });

  // SC-005 regression: a terminal state resolved before the Navigator exists used to be dropped
  // on the floor (`if (nav == null) return;`), and since the pending attempt is already cleared by
  // then, nothing would ever re-resolve it — the reconciliation card was lost for good.
  testWidgets('a terminal state reached before the navigator is built is surfaced once it exists', (tester) async {
    final house = _FakeHousehold();
    final svc = buildService(house);
    final services = AppServices(
      deepLinkService: _NoopDeepLinks(),
      householdRepositoryOverride: house,
      alexaConnectionService: svc,
    );

    // Resolve the mismatch *before* the app is ever pumped: no Navigator can possibly exist yet.
    await resolveMismatchInBackground(svc, house);
    expect(svc.flow.value.state, ConnectFlowState.needsReconciliation);

    await pumpWithRealIO(tester, FoodManagerApp(services: services));
    await tester.pumpAndSettle();

    expect(find.text('That was a different account'), findsOneWidget);
  });
}

class _NullSink implements AnalyticsSink {
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

class _MapSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String key) async => v[key];
  @override
  Future<void> write(String key, String value) async => v[key] = value;
  @override
  Future<void> delete(String key) async => v.remove(key);
}
