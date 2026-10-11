import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/services/web_auth_client.dart';

import '../test_support.dart';

/// Spec 030 (T044, CLAUDE.md "Error reporting"): every catch path in the sign-in code reports an
/// unexpected failure with an `auth.*` / `alexa.*` area and no personal data, and never reports a
/// connectivity failure (no connection is normal on a phone and not worth a report).

const String _pii = 'private.person@example.test';

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{'alexa_session_token': 'tok'};
  @override
  Future<String?> read(String key) async => v[key];
  @override
  Future<void> write(String key, String value) async => v[key] = value;
  @override
  Future<void> delete(String key) async => v.remove(key);
}

/// An API where every call fails with [error].
class _ThrowingApi extends AuthApi {
  _ThrowingApi(this.error) : super(baseUrl: 'http://127.0.0.1:1');
  Object error;

  Never _fail() => throw error;

  @override
  Future<int> emailStart({required String email, required String requestId}) async => _fail();
  @override
  Future<SignInResult> emailVerify({required String email, required String code, required String deviceId}) async => _fail();
  @override
  Future<SignInResult> signInWithGoogle({required String idToken, required String deviceId}) async => _fail();
  @override
  Future<SignInResult> redeemHandoff({required String handoff, required String codeVerifier, required String deviceId}) async => _fail();
  @override
  Future<Uri> beginWebSignIn(String provider, {required String codeChallenge}) async => _fail();
  @override
  Future<List<SignInMethodInfo>> listMethods({required String sessionToken}) async => _fail();
  @override
  Future<AddMethodResult> addEmailMethod({required String sessionToken, required String email, required String code}) async => _fail();
  @override
  Future<AddMethodResult> addGoogleMethod({required String sessionToken, required String idToken}) async => _fail();
  @override
  Future<AddMethodResult> addWebMethod({required String sessionToken, required String handoff, required String codeVerifier}) async => _fail();
  @override
  Future<void> removeMethod({required String sessionToken, required String provider, required String methodId}) async => _fail();
  @override
  Future<List<SignInMethodInfo>> merge({required String sessionToken, required String mergeTicket}) async => _fail();
}

class _FakeGoogle implements GoogleAuthClient {
  GoogleAccount? account = const GoogleAccount(email: _pii, name: 'P');
  @override
  GoogleAccount? get currentAccount => account;
  @override
  Future<GoogleAccount?> signIn() async => account;
  @override
  Future<void> signOut() async => account = null;
  @override
  Future<String?> idToken() async => 'google-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => account;
}

class _FakeWeb implements WebAuthClient {
  Object? error;
  @override
  Future<String> authenticate({required Uri url, required String callbackScheme}) async {
    final Object? e = error;
    if (e != null) throw e;
    return 'com.humpopgaming.foodmanager.auth://callback?handoff=h';
  }
}

class _ThrowingHousehold extends HouseholdRepository {
  _ThrowingHousehold(this.error) : super();
  Object error;
  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => throw error;
  @override
  Future<LinkStatusResult> linkStatusByAccount({String? originatingListId, String? originatingListName}) async => throw error;
  @override
  Future<LinkStatusResult> linkStatus({required String googleIdToken, String? originatingListId, String? originatingListName}) async =>
      throw error;
}

class _Sink implements AnalyticsSink {
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<(Object, String)> reports;

  setUp(() async {
    await createTempDocumentsDir();
    reports = <(Object, String)>[];
  });

  AuthService buildAuth(Object error, {_FakeWeb? web}) => AuthService(
        api: _ThrowingApi(error),
        sessionTokenStore: SessionTokenStore(store: _MemSecure()),
        accountStore: InMemorySignedInAccountStore(),
        deviceId: () async => 'device-1',
        webAuthClient: web ?? _FakeWeb(),
        googleSignIn: GoogleSignInService(client: _FakeGoogle(), markerStore: _MemSecure()..v['google_explicit_sign_in'] = '1'),
        onError: (Object e, StackTrace? s, String area) => reports.add((e, area)),
      );

  /// Every AuthService action that reaches the network, so a new one cannot be forgotten silently.
  final Map<String, Future<Object?> Function(AuthService)> actions = <String, Future<Object?> Function(AuthService)>{
    'startEmailCode': (AuthService s) => s.startEmailCode(_pii),
    'verifyEmailCode': (AuthService s) => s.verifyEmailCode(_pii, '123456'),
    'verifyEmailCode (add)': (AuthService s) => s.verifyEmailCode(_pii, '123456', addToAccount: true),
    'signInWithProvider': (AuthService s) => s.signInWithProvider(SignInProvider.microsoft),
    'signInWithProvider (add)': (AuthService s) => s.signInWithProvider(SignInProvider.amazon, addToAccount: true),
    'signInWithGoogle': (AuthService s) => s.signInWithGoogle(),
    'signInWithGoogle (add)': (AuthService s) => s.signInWithGoogle(addToAccount: true),
    'restoreExistingGoogleSession': (AuthService s) async {
      // No session token yet (the case this runs for).
      return s.restoreExistingGoogleSession();
    },
    'refreshMethods': (AuthService s) => s.refreshMethods(),
    'removeMethod': (AuthService s) => s.removeMethod(const SignInMethodInfo(id: 'm1', provider: 'email', email: _pii)),
    'merge': (AuthService s) => s.merge(const MergeOffer(ticket: 't')),
  };

  final List<Object Function()> connectivityErrors = <Object Function()>[
    () => const AuthOfflineException(),
    () => const SocketException('Network is unreachable'),
    () => TimeoutException('slow'),
    () => const HandshakeException('tls'),
    () => PlatformException(code: 'network_error', message: 'No network'),
  ];

  group('connectivity failures are never reported', () {
    for (final MapEntry<String, Future<Object?> Function(AuthService)> action in actions.entries) {
      test(action.key, () async {
        for (final Object Function() make in connectivityErrors) {
          reports.clear();
          final _MemSecure secure = _MemSecure();
          if (action.key == 'restoreExistingGoogleSession') secure.v.clear();
          final AuthService auth = AuthService(
            api: _ThrowingApi(make()),
            sessionTokenStore: SessionTokenStore(store: secure),
            accountStore: InMemorySignedInAccountStore(),
            deviceId: () async => 'device-1',
            webAuthClient: _FakeWeb()..error = make(),
            googleSignIn: GoogleSignInService(client: _FakeGoogle(), markerStore: _MemSecure()..v['google_explicit_sign_in'] = '1'),
            onError: (Object e, StackTrace? s, String area) => reports.add((e, area)),
          );

          await action.value(auth);

          expect(reports, isEmpty, reason: '${action.key} reported ${make().runtimeType}');
        }
      });
    }
  });

  group('unexpected failures are reported once, with an auth.* area and no personal data', () {
    final List<Object> unexpected = <Object>[
      AuthApiException(statusCode: 500, error: 'boom', body: 'server said $_pii'),
      const FormatException('bad json'),
      StateError('no browser'),
      const AuthTlsException(),
      const AuthUnexpectedRedirectException('evil.example.com'),
    ];

    for (final MapEntry<String, Future<Object?> Function(AuthService)> action in actions.entries) {
      test(action.key, () async {
        for (final Object error in unexpected) {
          reports.clear();
          final _FakeWeb web = _FakeWeb();
          final AuthService auth = buildAuth(error, web: web);
          // The browser step is only reached when starting the web flow succeeds; make it fail the
          // same unexpected way so those actions exercise their catch too.
          web.error = error;

          await action.value(auth);

          expect(reports.length, lessThanOrEqualTo(1), reason: '${action.key} reported more than once');
          for (final (Object e, String area) in reports) {
            expect(area, startsWith('auth.'), reason: action.key);
            expect(e.toString(), isNot(contains(_pii)), reason: '${action.key}: the report would carry personal data');
          }
        }
      });
    }

    test('a representative unexpected failure really is reported (the audit is not vacuous)', () async {
      final AuthService auth = buildAuth(const FormatException('bad json'));

      await auth.startEmailCode(_pii);

      expect(reports, hasLength(1));
      expect(reports.single.$2, 'auth.email_code');
    });

    test('expected answers (rate limit, wrong code, no connection, last method, ticket) are not reported', () async {
      for (final Object error in <Object>[
        const AuthRateLimitedException(retryAfterSeconds: 5),
        const AuthUnavailableException(),
        const AuthCodeException(expired: false, attemptsLeft: 2),
        const AuthCodeException(expired: true),
        const AuthHandoffException(),
        const AuthLastMethodException(),
        const AuthTicketException(),
        const AuthUnauthorizedException(),
      ]) {
        reports.clear();
        for (final Future<Object?> Function(AuthService) action in actions.values) {
          await action(buildAuth(error));
        }
        expect(reports, isEmpty, reason: '${error.runtimeType} is an expected answer');
      }
    });
  });

  group('AlexaConnectionService', () {
    AlexaConnectionService buildAlexa(Object error, {bool withToken = true}) {
      final _MemSecure secure = _MemSecure();
      if (!withToken) secure.v.clear();
      return AlexaConnectionService(
        householdRepository: _ThrowingHousehold(error),
        sessionTokenStore: SessionTokenStore(store: secure),
        analytics: AnalyticsService(settingsService: SettingsService(), sink: _Sink(), enabled: true),
        googleSignInService: GoogleSignInService(client: _FakeGoogle(), markerStore: _MemSecure()..v['google_explicit_sign_in'] = '1'),
        onError: (Object e, StackTrace? s, String area) => reports.add((e, area)),
        retryTimer: (Duration d, void Function() cb) => Timer(const Duration(days: 1), cb)..cancel(),
      );
    }

    test('refresh and confirmLink never report connectivity failures', () async {
      // The household API talks dart:io directly, so its connectivity failures are the raw ones.
      for (final Object Function() make in connectivityErrors.skip(1).take(3)) {
        reports.clear();
        final AlexaConnectionService byAccount = buildAlexa(make());
        await byAccount.refresh();
        byAccount.beginConnect(entryPoint: ConnectEntryPoint.settings);
        await byAccount.confirmLink();

        final AlexaConnectionService byGoogle = buildAlexa(make(), withToken: false);
        await byGoogle.refresh();
        byGoogle.beginConnect(entryPoint: ConnectEntryPoint.settings);
        await byGoogle.confirmLink();

        expect(reports, isEmpty, reason: make().runtimeType.toString());
      }
    });

    test('an unexpected server failure is reported with an alexa.* area', () async {
      final AlexaConnectionService byAccount = buildAlexa(HouseholdRequestException(statusCode: 500, body: 'oops'));
      await byAccount.refresh();
      byAccount.beginConnect(entryPoint: ConnectEntryPoint.settings);
      await byAccount.confirmLink();

      expect(reports, isNotEmpty);
      expect(reports.map((r) => r.$2), everyElement(startsWith('alexa.')));
    });
  });
}
