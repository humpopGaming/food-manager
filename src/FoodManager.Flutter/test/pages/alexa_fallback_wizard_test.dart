import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/pages/alexa_connect_flow.dart';
import 'package:food_manager/pages/alexa_fallback_wizard_page.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/alexa_link_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  GoogleAccount? _current;
  bool signInSucceeds = true;
  @override
  GoogleAccount? get currentAccount => _current;
  @override
  Future<GoogleAccount?> signIn() async =>
      _current = signInSucceeds ? const GoogleAccount(email: 'alice@example.com', name: 'Alice') : null;
  @override
  Future<void> signOut() async => _current = null;
  @override
  Future<String?> idToken() async => _current == null ? null : 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold({required this.linkStatusResult});
  LinkStatusResult linkStatusResult;
  int identityPolls = 0;

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
      email: 'alice@example.com', name: 'Alice', designatedHouseholdId: null, designatedListName: null, alexaLinked: linkStatusResult.isLinked);
  @override
  Future<void> createConnectAttempt({required String nonce, required String codeChallenge, required String deviceId, String? originatingListId, String? originatingListName, String? initiatingGoogleSubject}) async {}
  @override
  Future<LinkStatusResult> linkStatus({String? nonce, String? code, String? codeVerifier, String? googleIdToken}) async {
    if (googleIdToken != null) identityPolls++;
    return linkStatusResult;
  }
}

class _Sink implements AnalyticsSink {
  final List<({String name, Map<String, Object?> params})> events = <({String name, Map<String, Object?> params})>[];
  @override
  Future<void> logEvent(String name, Map<String, Object?> p) async => events.add((name: name, params: p));
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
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

class _NoAlexaLauncher implements UrlLauncher {
  @override
  Future<bool> canLaunch(Uri url) async => false; // no Alexa app -> primary path unavailable
  @override
  Future<bool> launch(Uri url) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  ({AlexaConnectionService svc, _FakeGoogleAuthClient google, _FakeHousehold house, _Sink sink}) build({
    required LinkStatusResult linkStatusResult,
  }) {
    final google = _FakeGoogleAuthClient();
    final house = _FakeHousehold(linkStatusResult: linkStatusResult);
    final sink = _Sink();
    final svc = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: SessionTokenStore(store: _MapSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
      googleSignInService: GoogleSignInService(client: google),
      linkService: AlexaLinkService(launcher: _NoAlexaLauncher(), random: Random(1)),
    );
    return (svc: svc, google: google, house: house, sink: sink);
  }

  testWidgets('the wizard is never reachable on the normal path — only after a failed primary attempt', (tester) async {
    final b = build(linkStatusResult: LinkStatusResult(status: 'pending'));
    await tester.pumpWidget(MaterialApp(
      home: AlexaConnectFlowPage(
        connectionService: b.svc,
        analytics: AnalyticsService(settingsService: SettingsService(), sink: b.sink, enabled: true),
      ),
    ));
    // Intro screen — no wizard yet.
    expect(find.text('First, sign in with Google'), findsNothing);

    await tester.tap(find.byKey(const Key('connect-flow-continue')));
    await tester.pumpAndSettle();

    // canLaunch == false → fallback wizard entered.
    expect(find.text('First, sign in with Google'), findsOneWidget);
    expect(b.sink.events.map((e) => e.name), contains('alexa_fallback_shown'));
  });

  testWidgets('step order is sign in first, then the skill-store deep link', (tester) async {
    final b = build(linkStatusResult: LinkStatusResult(status: 'pending'));
    await tester.pumpWidget(MaterialApp(home: AlexaFallbackWizardPage(connectionService: b.svc)));

    expect(find.byKey(const Key('fallback-signin')), findsOneWidget);
    expect(find.byKey(const Key('fallback-open-store')), findsNothing);

    await tester.tap(find.byKey(const Key('fallback-signin')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fallback-open-store')), findsOneWidget);
    expect(b.sink.events.map((e) => e.name), contains('alexa_fallback_signin_done'));
  });

  testWidgets('"I\'ve enabled it" polls by identity and, when linked, applies designation + completes with used_fallback', (tester) async {
    final b = build(linkStatusResult: LinkStatusResult(
      status: 'linked', sessionToken: 'tok', voiceListSet: 'prompt', voiceLinkStatus: null,
    ));
    await tester.pumpWidget(MaterialApp(home: AlexaFallbackWizardPage(connectionService: b.svc)));

    await tester.tap(find.byKey(const Key('fallback-signin')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fallback-confirm')));
    await tester.pumpAndSettle();

    expect(b.house.identityPolls, greaterThanOrEqualTo(1));
    final completed = b.sink.events.firstWhere((e) => e.name == 'alexa_connect_completed');
    expect(completed.params['used_fallback'], isTrue);
  });

  testWidgets('a still-failed confirmation routes to the troubleshooting screen', (tester) async {
    final b = build(linkStatusResult: LinkStatusResult(status: 'not_linked'));
    await tester.pumpWidget(MaterialApp(home: AlexaFallbackWizardPage(connectionService: b.svc)));

    await tester.tap(find.byKey(const Key('fallback-signin')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fallback-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('Connecting Alexa — help'), findsOneWidget);
  });
}
