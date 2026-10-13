import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/pages/alexa_connect_flow.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/services/signed_in_account_store.dart';

import '../test_support.dart';

/// Spec 030 (T032): the connection is checked by account, so "Check connection" first asks a
/// signed-out user to sign in with whichever method they use, then checks.

class _NoGoogle implements GoogleAuthClient {
  @override
  GoogleAccount? get currentAccount => null;
  @override
  Future<GoogleAccount?> signIn() async => null;
  @override
  Future<void> signOut() async {}
  @override
  Future<String?> idToken() async => null;
  @override
  Future<GoogleAccount?> restoreSession() async => null;
}

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String key) async => v[key];
  @override
  Future<void> write(String key, String value) async => v[key] = value;
  @override
  Future<void> delete(String key) async => v.remove(key);
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold(this._secure) : super();
  final _MemSecure _secure;
  int byAccountCalls = 0;
  String? bearerSeen;

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
      email: 'z@example.com', name: '', designatedHouseholdId: null, designatedListName: null, alexaLinked: true, signedIn: true);

  @override
  Future<LinkStatusResult> linkStatusByAccount({String? originatingListId, String? originatingListName}) async {
    byAccountCalls++;
    bearerSeen = _secure.v['alexa_session_token'];
    return LinkStatusResult(status: 'linked', voiceListSet: 'prompt');
  }
}

class _FakeAuthApi extends AuthApi {
  _FakeAuthApi() : super(baseUrl: 'http://127.0.0.1:1');
  @override
  Future<int> emailStart({required String email, required String requestId}) async => 60;
  @override
  Future<SignInResult> emailVerify({required String email, required String code, required String deviceId}) async =>
      const SignInResult(
        sessionToken: 'tok-z',
        account: SignedInAccount(email: 'z@example.com', methods: <SignInMethodInfo>[
          SignInMethodInfo(id: 'm1', provider: 'email', email: 'z@example.com'),
        ]),
      );
}

class _Sink implements AnalyticsSink {
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MemSecure secure;
  late _FakeHousehold household;
  late AlexaConnectionService svc;
  late AuthService auth;

  setUp(() async {
    await createTempDocumentsDir();
    secure = _MemSecure();
    household = _FakeHousehold(secure);
    auth = AuthService(
      api: _FakeAuthApi(),
      sessionTokenStore: SessionTokenStore(store: secure),
      accountStore: SignedInAccountStore(),
      deviceId: () async => 'device-1',
    );
    svc = AlexaConnectionService(
      householdRepository: household,
      sessionTokenStore: SessionTokenStore(store: secure),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: _Sink(), enabled: true),
      googleSignInService: GoogleSignInService(client: _NoGoogle(), markerStore: _MemSecure()),
      authService: auth,
    );
    svc.beginConnect(entryPoint: ConnectEntryPoint.settings);
  });

  Future<void> openFlow(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: AlexaConnectFlowPage(
        connectionService: svc,
        analytics: AnalyticsService(settingsService: SettingsService(), sink: _Sink(), enabled: true),
        authService: auth,
      ),
    ));
  }

  testWidgets('signed out: Check connection opens the sign-in page first, and checks nothing yet', (tester) async {
    await openFlow(tester);

    await tester.tap(find.byKey(const Key('connect-flow-confirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sign-in-email')), findsOneWidget);
    expect(household.byAccountCalls, 0);
    expect(svc.flow.value.state, ConnectFlowState.idle);
  });

  testWidgets('backing out of sign-in leaves the instructions as they were and checks nothing', (tester) async {
    await openFlow(tester);
    await tester.tap(find.byKey(const Key('connect-flow-confirm')));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('connect-flow-confirm')), findsOneWidget);
    expect(find.text('Connect Food Manager to Alexa'), findsOneWidget);
    expect(household.byAccountCalls, 0);
  });

  testWidgets('signing in with email then checks by account, with the new session token, and connects', (tester) async {
    await openFlow(tester);
    await tester.tap(find.byKey(const Key('connect-flow-confirm')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sign-in-email')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('email-address-field')), 'z@example.com');
    await tester.tap(find.byKey(const Key('email-send-code')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('email-code-field')), '123456');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('email-verify')));
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    await tester.pumpAndSettle();

    expect(household.byAccountCalls, 1);
    expect(household.bearerSeen, 'tok-z');
    expect(svc.flow.value.state, ConnectFlowState.succeeded);
    expect(find.text('Connected'), findsOneWidget);
  });

  testWidgets('already signed in: Check connection goes straight to the check', (tester) async {
    secure.v['alexa_session_token'] = 'existing';
    await openFlow(tester);

    await tester.tap(find.byKey(const Key('connect-flow-confirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sign-in-email')), findsNothing);
    expect(household.byAccountCalls, 1);
    expect(svc.flow.value.state, ConnectFlowState.succeeded);
  });
}
