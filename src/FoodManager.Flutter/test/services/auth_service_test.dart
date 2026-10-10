import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/signed_in_account_store.dart';

import '../test_support.dart';

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _FakeApi extends AuthApi {
  _FakeApi() : super(baseUrl: 'http://127.0.0.1:1');

  final List<String> startRequestIds = <String>[];
  Object? startError;
  Object? verifyError;
  int startCalls = 0;
  int verifyCalls = 0;
  SignInResult verifyResult = const SignInResult(
    sessionToken: 'tok-1',
    created: true,
    account: SignedInAccount(
      email: 'a@example.com',
      methods: <SignInMethodInfo>[SignInMethodInfo(id: 'm1', provider: 'email', email: 'a@example.com')],
    ),
  );

  @override
  Future<int> emailStart({required String email, required String requestId}) async {
    startCalls++;
    startRequestIds.add(requestId);
    final Object? error = startError;
    if (error != null) throw error;
    return 60;
  }

  @override
  Future<SignInResult> emailVerify({required String email, required String code, required String deviceId}) async {
    verifyCalls++;
    final Object? error = verifyError;
    if (error != null) throw error;
    return verifyResult;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeApi api;
  late _MemSecure secure;
  late DateTime now;
  late List<String> reports;

  AuthService build() => AuthService(
        api: api,
        sessionTokenStore: SessionTokenStore(store: secure),
        accountStore: SignedInAccountStore(),
        deviceId: () async => 'device-1',
        onError: (Object e, StackTrace? s, String area) => reports.add('$area:${e.runtimeType}'),
        now: () => now,
      );

  setUp(() async {
    await createTempDocumentsDir();
    api = _FakeApi();
    secure = _MemSecure();
    now = DateTime(2026, 10, 10, 10);
    reports = <String>[];
  });

  group('startEmailCode', () {
    test('succeeds, and a retry after a failed attempt reuses the same request id', () async {
      final AuthService service = build();
      api.startError = const AuthOfflineException();

      final AuthResult first = await service.startEmailCode('a@example.com');
      api.startError = null;
      final AuthResult retry = await service.startEmailCode('A@Example.com ');

      expect(first.failure, AuthFailure.offline);
      expect(retry.ok, isTrue);
      expect(api.startRequestIds, hasLength(2));
      expect(api.startRequestIds[0], api.startRequestIds[1]);
    });

    test('a resend after a successful send uses a fresh request id', () async {
      final AuthService service = build();
      await service.startEmailCode('a@example.com');
      now = now.add(const Duration(seconds: 61));

      final AuthResult resend = await service.startEmailCode('a@example.com');

      expect(resend.ok, isTrue);
      expect(api.startRequestIds[0], isNot(api.startRequestIds[1]));
    });

    test('is blocked client-side for 60 seconds after a send, without calling the server', () async {
      final AuthService service = build();
      await service.startEmailCode('a@example.com');
      now = now.add(const Duration(seconds: 20));

      final AuthResult tooSoon = await service.startEmailCode('a@example.com');

      expect(tooSoon.failure, AuthFailure.rateLimited);
      expect(tooSoon.retryAfterSeconds, 40);
      expect(api.startCalls, 1);
      expect(service.resendSecondsRemaining('a@example.com'), 40);
    });

    test('maps server limits, outages and bad addresses without reporting them', () async {
      final AuthService service = build();

      api.startError = const AuthRateLimitedException(retryAfterSeconds: 99);
      final AuthResult limited = await service.startEmailCode('a@example.com');
      api.startError = const AuthUnavailableException();
      final AuthResult unavailable = await service.startEmailCode('a@example.com');
      api.startError = const AuthApiException(statusCode: 400);
      final AuthResult invalid = await service.startEmailCode('a@example.com');

      expect(limited.failure, AuthFailure.rateLimited);
      expect(limited.retryAfterSeconds, 99);
      expect(unavailable.failure, AuthFailure.unavailable);
      expect(invalid.failure, AuthFailure.invalidAddress);
      expect(reports, isEmpty);
    });

    test('connectivity failures are not reported; unexpected ones are, with an auth.* area', () async {
      final AuthService service = build();

      api.startError = const AuthOfflineException();
      await service.startEmailCode('a@example.com');
      expect(reports, isEmpty);

      api.startError = const FormatException('bad body');
      final AuthResult failed = await service.startEmailCode('a@example.com');

      expect(failed.failure, AuthFailure.failed);
      expect(reports, <String>['auth.email_code:FormatException']);
    });
  });

  group('verifyEmailCode', () {
    test('stores the session token securely, caches the account and publishes it', () async {
      final AuthService service = build();

      final AuthResult result = await service.verifyEmailCode('a@example.com', '123456');

      expect(result.ok, isTrue);
      expect(secure.values.values, contains('tok-1'));
      expect(service.account.value!.email, 'a@example.com');
      // Cached for offline display, and the token is NOT in the cache.
      final SignedInAccount? cached = await SignedInAccountStore().read();
      expect(cached!.email, 'a@example.com');
      expect(cached.toJson().toString(), isNot(contains('tok-1')));
    });

    test('a wrong code reports attempts left; an expired one says so; neither is reported as an error', () async {
      final AuthService service = build();

      api.verifyError = const AuthCodeException(expired: false, attemptsLeft: 3);
      final AuthResult wrong = await service.verifyEmailCode('a@example.com', '000000');
      api.verifyError = const AuthCodeException(expired: true);
      final AuthResult expired = await service.verifyEmailCode('a@example.com', '000000');

      expect(wrong.failure, AuthFailure.codeMismatch);
      expect(wrong.attemptsLeft, 3);
      expect(expired.failure, AuthFailure.codeExpired);
      expect(service.account.value, isNull);
      expect(secure.values, isEmpty);
      expect(reports, isEmpty);
    });

    test('offline while verifying keeps the user signed out and does not report', () async {
      final AuthService service = build();
      api.verifyError = const AuthOfflineException();

      final AuthResult result = await service.verifyEmailCode('a@example.com', '123456');

      expect(result.failure, AuthFailure.offline);
      expect(reports, isEmpty);
    });
  });

  group('hydrate / signOut', () {
    test('hydrate restores the cached account before any network call', () async {
      await build().verifyEmailCode('a@example.com', '123456');

      final AuthService fresh = build();
      expect(fresh.account.value, isNull);
      await fresh.hydrate();

      expect(fresh.account.value!.email, 'a@example.com');
      expect(api.verifyCalls, 1);
    });

    test('hydrate does not trust a cache without a session token', () async {
      await build().verifyEmailCode('a@example.com', '123456');
      secure.values.clear();

      final AuthService fresh = build();
      await fresh.hydrate();

      expect(fresh.account.value, isNull);
    });

    test('signOut clears the token and the cached account', () async {
      final AuthService service = build();
      await service.verifyEmailCode('a@example.com', '123456');

      await service.signOut();

      expect(service.account.value, isNull);
      expect(secure.values, isEmpty);
      expect(await SignedInAccountStore().read(), isNull);
    });
  });
}
