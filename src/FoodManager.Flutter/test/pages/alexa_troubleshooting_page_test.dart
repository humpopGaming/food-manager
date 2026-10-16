import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/pages/alexa_troubleshooting_page.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_support.dart';

/// Spec 030 (T034): after a check that found no link while the user IS signed in, the likeliest
/// cause is that Alexa is linked under a different sign-in method, so the help page says so.

const String _hint = 'Alexa may be linked to a different sign-in. Sign in to Food Manager with the method you '
    'used in the Alexa app, or add it in Settings > Linked sign-in methods.';

class _FakeGoogle implements GoogleAuthClient {
  GoogleAccount? account = const GoogleAccount(email: 'a@b.c', name: 'A');
  @override
  GoogleAccount? get currentAccount => account;
  @override
  Future<GoogleAccount?> signIn() async => account;
  @override
  Future<void> signOut() async => account = null;
  @override
  Future<String?> idToken() async => account == null ? null : 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => account;
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold({this.pollResult}) : super();
  final LinkStatusResult? pollResult;
  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
      email: 'a@b.c', name: 'A', designatedHouseholdId: null, designatedListName: null, alexaLinked: false);
  @override
  Future<LinkStatusResult> linkStatus({
    required String googleIdToken,
    String? originatingListId,
    String? originatingListName,
  }) async =>
      pollResult ?? LinkStatusResult(status: 'not_linked');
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

AlexaConnectionService _service({LinkStatusResult? pollResult}) => AlexaConnectionService(
      householdRepository: _FakeHousehold(pollResult: pollResult),
      sessionTokenStore: SessionTokenStore(store: _MapSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: _NullSink(), enabled: false),
      googleSignInService: GoogleSignInService(client: _FakeGoogle()),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> pumpPage(WidgetTester tester, AlexaConnectionService? service, {AuthService? authService}) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: AlexaTroubleshootingPage(connectionService: service, authService: authService),
    ));
    await tester.pumpAndSettle();
  }

  AuthService authService() => AuthService(
        api: AuthApi(baseUrl: 'http://127.0.0.1:1'),
        sessionTokenStore: SessionTokenStore(store: _MapSecure()),
        accountStore: InMemorySignedInAccountStore(),
        deviceId: () async => 'device-1',
      );

  testWidgets('the tips no longer insist on a Google account', (tester) async {
    await pumpPage(tester, null);

    expect(find.text('Use the same sign-in method'), findsOneWidget);
    expect(find.textContaining('same Google account'), findsNothing);
    expect(find.textContaining('Amazon, Google, Microsoft or email'), findsOneWidget);
  });

  testWidgets('after a signed-in check that found no link, the different-sign-in hint is shown', (tester) async {
    final AlexaConnectionService svc = _service()..beginConnect(entryPoint: ConnectEntryPoint.settings);
    final bool linked = await svc.confirmLink();
    expect(linked, isFalse);
    expect(svc.flow.value.failureReason, ConnectFailureReason.notLinked);

    await pumpPage(tester, svc);

    expect(find.text(_hint), findsOneWidget);
    expect(find.byKey(const Key('troubleshooting-different-sign-in-hint')), findsOneWidget);
  });

  testWidgets('after a check that found the link was removed here, the page says to disable and re-enable the '
      'skill in the Alexa app, not to sign in with another method', (tester) async {
    final AlexaConnectionService svc =
        _service(pollResult: LinkStatusResult(status: 'not_linked', alexaPreviouslyLinked: true))
          ..beginConnect(entryPoint: ConnectEntryPoint.settings);
    await svc.confirmLink();
    expect(svc.flow.value.failureReason, ConnectFailureReason.relinkInAlexa);

    await pumpPage(tester, svc);

    expect(find.byKey(const Key('troubleshooting-relink-hint')), findsOneWidget);
    expect(find.textContaining('tap Disable Skill, then Enable to Use'), findsWidgets);
    expect(find.textContaining('the method you use in Food Manager'), findsOneWidget);
    expect(find.byKey(const Key('troubleshooting-different-sign-in-hint')), findsNothing);
  });

  testWidgets('the re-link hint names the sign-in method used here', (tester) async {
    final AlexaConnectionService svc =
        _service(pollResult: LinkStatusResult(status: 'not_linked', alexaPreviouslyLinked: true))
          ..beginConnect(entryPoint: ConnectEntryPoint.settings);
    await svc.confirmLink();
    final _MapSecure secure = _MapSecure()..v['alexa_session_token'] = 'tok';
    final InMemorySignedInAccountStore cache = InMemorySignedInAccountStore();
    await cache.write(const SignedInAccount(
        email: 'a@b.c', methods: <SignInMethodInfo>[SignInMethodInfo(provider: 'amazon', id: 'm1')]));
    final AuthService auth = AuthService(
      api: AuthApi(baseUrl: 'http://127.0.0.1:1'),
      sessionTokenStore: SessionTokenStore(store: secure),
      accountStore: cache,
      deviceId: () async => 'device-1',
    );
    await tester.runAsync(auth.hydrate);

    await pumpPage(tester, svc, authService: auth);

    expect(find.textContaining('and sign in with Amazon.'), findsOneWidget);
  });

  testWidgets('the tips say what to do when the skill is already enabled', (tester) async {
    await pumpPage(tester, null);

    expect(find.text('Skill already enabled?'), findsOneWidget);
  });

  testWidgets('after a server fault, the page says Food Manager had a problem and does not blame the '
      'sign-in method', (tester) async {
    final AlexaConnectionService svc = _service(pollResult: LinkStatusResult(status: 'error', httpStatus: 500))
      ..beginConnect(entryPoint: ConnectEntryPoint.settings);
    await svc.confirmLink();
    expect(svc.flow.value.failureReason, ConnectFailureReason.server);

    await pumpPage(tester, svc);

    expect(find.byKey(const Key('troubleshooting-service-problem-hint')), findsOneWidget);
    expect(find.textContaining('had a problem'), findsOneWidget);
    expect(find.byKey(const Key('troubleshooting-different-sign-in-hint')), findsNothing);
  });

  testWidgets('the different-sign-in hint is announced as a live region', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final AlexaConnectionService svc = _service()..beginConnect(entryPoint: ConnectEntryPoint.settings);
    await svc.confirmLink();
    await pumpPage(tester, svc);

    final SemanticsNode node = tester.getSemantics(find.text(_hint));
    expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
  });

  testWidgets('the hint is not shown on the standalone help page, or when the failure was something else', (tester) async {
    await pumpPage(tester, null);
    expect(find.text(_hint), findsNothing);

    final AlexaConnectionService svc = _service();
    svc.beginConnect(entryPoint: ConnectEntryPoint.settings);
    await pumpPage(tester, svc); // idle: nothing has failed
    expect(find.text(_hint), findsNothing);
  });

  testWidgets('the hint offers "Add a sign-in method", which opens the add flow', (tester) async {
    final AlexaConnectionService svc = _service()..beginConnect(entryPoint: ConnectEntryPoint.settings);
    await svc.confirmLink();
    await pumpPage(tester, svc, authService: authService());

    expect(find.byKey(const Key('troubleshooting-add-sign-in-method')), findsOneWidget);
    await tester.tap(find.byKey(const Key('troubleshooting-add-sign-in-method')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sign-in-email')), findsOneWidget);
    expect(find.text('Add a sign-in method'), findsWidgets);
  });

  testWidgets('without a sign-in service (or the hint) there is no add button', (tester) async {
    final AlexaConnectionService svc = _service()..beginConnect(entryPoint: ConnectEntryPoint.settings);
    await svc.confirmLink();
    await pumpPage(tester, svc);
    expect(find.text(_hint), findsOneWidget);
    expect(find.byKey(const Key('troubleshooting-add-sign-in-method')), findsNothing);

    await pumpPage(tester, null, authService: authService());
    expect(find.byKey(const Key('troubleshooting-add-sign-in-method')), findsNothing);
  });

  testWidgets('the page meets the accessibility guidelines with the hint shown', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final AlexaConnectionService svc = _service()..beginConnect(entryPoint: ConnectEntryPoint.settings);
    await svc.confirmLink();

    await pumpPage(tester, svc, authService: authService());

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
