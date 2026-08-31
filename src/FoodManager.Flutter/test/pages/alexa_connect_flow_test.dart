import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/pages/alexa_connect_flow.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/alexa_link_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold() : super();

  final List<String> createdNonces = <String>[];
  final List<LinkStatusResult> queue = <LinkStatusResult>[];
  VoiceLinkStatus statusToReturn = VoiceLinkStatus(
      email: 'a@b.c', name: 'A', designatedHouseholdId: null, designatedListName: null, alexaLinked: false);

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => statusToReturn;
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

class _Sink implements AnalyticsSink {
  final List<String> events = <String>[];
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async => events.add(name);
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

class _NoopLauncher implements UrlLauncher {
  @override
  Future<bool> launch(Uri url) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  late AlexaConnectionService svc;
  late _FakeHousehold house;
  late _Sink sink;

  // The page no longer has (and can no longer have) a way to set the flow state — `flow` is a
  // ValueListenable. Every screen below is therefore reached by driving the real service through
  // a real transition, which is what makes these tests assert the actual state → screen mapping.
  Widget harness() {
    house = _FakeHousehold();
    sink = _Sink();
    svc = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: SessionTokenStore(store: _MapSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
      linkService: AlexaLinkService(launcher: _NoopLauncher(), random: Random(1)),
    );
    return MaterialApp(
      home: AlexaConnectFlowPage(
        connectionService: svc,
        analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
        originatingListId: 'h1',
        originatingListName: 'Groceries',
      ),
    );
  }

  testWidgets('idle shows the intro with a Continue action', (tester) async {
    await tester.pumpWidget(harness());
    expect(find.text('Connect Food Manager to Alexa'), findsOneWidget);
    expect(find.byKey(const Key('connect-flow-continue')), findsOneWidget);
  });

  testWidgets('awaitingReturn (launched, no answer yet) shows a spinner', (tester) async {
    await tester.pumpWidget(harness());
    await svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    await tester.pump();
    expect(svc.flow.value.state, ConnectFlowState.awaitingReturn);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('succeeded shows the connected state', (tester) async {
    await tester.pumpWidget(harness());
    await svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    house.statusToReturn = VoiceLinkStatus(
        email: 'a@b.c', name: 'A', designatedHouseholdId: 'h1', designatedListName: 'Groceries',
        alexaLinked: true, signedIn: true);
    house.queue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok', voiceListSet: 'auto'));
    await svc.onAppResumed();
    await tester.pump();

    expect(svc.flow.value.state, ConnectFlowState.succeeded);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.byKey(const Key('connect-flow-done')), findsOneWidget);
  });

  testWidgets('failed offers retry + help and leaves nothing connected/designated', (tester) async {
    await tester.pumpWidget(harness());
    await svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    house.queue.add(LinkStatusResult(status: 'expired'));
    await svc.onAppResumed();
    await tester.pump();

    expect(svc.flow.value.state, ConnectFlowState.failed);
    expect(find.byKey(const Key('connect-flow-retry')), findsOneWidget);
    expect(find.byKey(const Key('connect-flow-help')), findsOneWidget);
    expect(svc.status.value, isNull); // nothing connected
    expect(svc.lastDesignationSkipped, isNull);
  });

  testWidgets('abandoned renders the same didn\'t-finish screen as failed', (tester) async {
    await tester.pumpWidget(harness());
    await svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    await svc.abandonFlow();
    await tester.pump();

    expect(svc.flow.value.state, ConnectFlowState.abandoned);
    expect(find.byKey(const Key('connect-flow-retry')), findsOneWidget);
  });

  testWidgets('needsReconciliation renders the reconciliation card', (tester) async {
    await tester.pumpWidget(harness());
    await svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    house.queue.add(LinkStatusResult(
        status: 'identity_mismatch', identityChanged: true, completingEmail: 'bob@example.com'));
    await svc.onAppResumed();
    await tester.pump();

    expect(find.text('That was a different account'), findsOneWidget);
  });

  testWidgets('the page never writes flow state — Continue drives it through the service', (tester) async {
    await tester.pumpWidget(harness());

    await tester.tap(find.byKey(const Key('connect-flow-continue')));
    // Not pumpAndSettle: the in-progress screen's CircularProgressIndicator never settles.
    await tester.pump();
    await tester.pump();

    expect(house.createdNonces, hasLength(1));
    expect(sink.events, contains('alexa_connect_intro_continued'));
    expect(sink.events, contains('alexa_connect_started'));
    expect(sink.events, contains('alexa_a2a_launched'));
    expect(svc.flow.value.state, ConnectFlowState.awaitingReturn);
  });
}
