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
  LaunchOutcome? _n;
  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
      email: 'a@b.c', name: 'A', designatedHouseholdId: null, designatedListName: null, alexaLinked: false);
  @override
  Future<void> createConnectAttempt({required String nonce, required String codeChallenge, required String deviceId, String? originatingListId, String? originatingListName, String? initiatingGoogleSubject}) async {}
  @override
  Future<LinkStatusResult> linkStatus({String? nonce, String? code, String? codeVerifier, String? googleIdToken}) async => LinkStatusResult(status: 'pending');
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  late AlexaConnectionService svc;
  late _Sink sink;

  Widget harness() {
    sink = _Sink();
    svc = AlexaConnectionService(
      householdRepository: _FakeHousehold(),
      sessionTokenStore: SessionTokenStore(store: _MapSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
      linkService: AlexaLinkService(
        launcher: _NoopLauncher(),
        random: Random(1),
      ),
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

  testWidgets('intro shows a Continue action', (tester) async {
    await tester.pumpWidget(harness());
    expect(find.text('Connect Food Manager to Alexa'), findsOneWidget);
    expect(find.byKey(const Key('connect-flow-continue')), findsOneWidget);
  });

  testWidgets('in-progress shows a spinner', (tester) async {
    await tester.pumpWidget(harness());
    svc.flowPhase.value = ConnectFlowPhase.inProgress;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('success shows the connected state', (tester) async {
    await tester.pumpWidget(harness());
    await svc.refresh();
    svc.flowPhase.value = ConnectFlowPhase.success;
    await tester.pump();
    expect(find.text('Connected'), findsOneWidget);
    expect(find.byKey(const Key('connect-flow-done')), findsOneWidget);
  });

  testWidgets("didn't-finish offers retry + help and leaves nothing connected/designated", (tester) async {
    await tester.pumpWidget(harness());
    svc.flowPhase.value = ConnectFlowPhase.didntFinish;
    await tester.pump();

    expect(find.byKey(const Key('connect-flow-retry')), findsOneWidget);
    expect(find.byKey(const Key('connect-flow-help')), findsOneWidget);
    expect(svc.status.value, isNull); // nothing connected
    expect(svc.lastDesignationSkipped, isNull);
  });
}

class _NoopLauncher implements UrlLauncher {
  @override
  Future<bool> canLaunch(Uri url) async => true;
  @override
  Future<bool> launch(Uri url) async => true;
}
