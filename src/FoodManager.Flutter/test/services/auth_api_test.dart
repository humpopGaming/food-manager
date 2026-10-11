import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/services/auth_api.dart';

class _Seen {
  _Seen(this.method, this.path, this.body, this.authorization);
  final String method;
  final String path;
  final Map<String, dynamic> body;
  final String? authorization;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late AuthApi api;
  final List<_Seen> seen = <_Seen>[];
  int status = 200;
  Object? responseBody = <String, dynamic>{};
  Duration? delay;
  String? redirectTo;
  String? retryAfterHeader;

  // TestWidgetsFlutterBinding installs a global HttpOverrides that returns a canned 400 for every
  // dart:io HttpClient; lift it for a real loopback call (same as household_repository_test).
  setUp(() async {
    HttpOverrides.global = null;
    seen.clear();
    status = 200;
    responseBody = <String, dynamic>{};
    delay = null;
    redirectTo = null;
    retryAfterHeader = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      final String raw = await utf8.decoder.bind(request).join();
      seen.add(_Seen(request.method, request.uri.toString(),
          raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw) as Map<String, dynamic>,
          request.headers.value(HttpHeaders.authorizationHeader)));
      if (delay != null) await Future<void>.delayed(delay!);
      request.response.statusCode = status;
      if (redirectTo != null) request.response.headers.set(HttpHeaders.locationHeader, redirectTo!);
      if (retryAfterHeader != null) request.response.headers.set(HttpHeaders.retryAfterHeader, retryAfterHeader!);
      request.response.headers.contentType = ContentType.json;
      request.response.write(responseBody is String ? responseBody : jsonEncode(responseBody));
      await request.response.close();
    });
    api = AuthApi(baseUrl: 'http://127.0.0.1:${server.port}');
  });

  tearDown(() async {
    await server.close(force: true);
  });

  Map<String, dynamic> signInBody() => <String, dynamic>{
        'sessionToken': 'tok-1',
        'created': true,
        'account': <String, dynamic>{
          'email': 'a@example.com',
          'name': null,
          'methods': <dynamic>[
            <String, dynamic>{'id': 'm1', 'provider': 'email', 'email': 'a@example.com', 'addedAt': '2026-10-10T10:00:00Z'},
          ],
        },
      };

  group('email start / verify', () {
    test('emailStart posts the address and request id and reads the resend delay', () async {
      status = 202;
      responseBody = <String, dynamic>{'resendAfterSeconds': 60};

      final int resend = await api.emailStart(email: 'a@example.com', requestId: 'req-1');

      expect(resend, 60);
      expect(seen.single.method, 'POST');
      expect(seen.single.path, '/auth/email/start');
      expect(seen.single.body, <String, dynamic>{'email': 'a@example.com', 'requestId': 'req-1'});
    });

    test('emailStart maps 429 to AuthRateLimitedException with retryAfterSeconds', () async {
      status = 429;
      responseBody = <String, dynamic>{'error': 'rate_limited', 'retryAfterSeconds': 42};

      await expectLater(
        api.emailStart(email: 'a@example.com', requestId: 'r'),
        throwsA(isA<AuthRateLimitedException>().having((AuthRateLimitedException e) => e.retryAfterSeconds, 'retryAfter', 42)),
      );
    });

    test('emailVerify maps a 429 with reason daily_limit to a daily-limit AuthRateLimitedException', () async {
      status = 429;
      responseBody = <String, dynamic>{'error': 'rate_limited', 'retryAfterSeconds': 40000, 'reason': 'daily_limit'};

      await expectLater(
        api.emailVerify(email: 'a@example.com', code: '123456', deviceId: 'd'),
        throwsA(isA<AuthRateLimitedException>().having((AuthRateLimitedException e) => e.dailyLimit, 'dailyLimit', true)),
      );
    });

    test('a 429 without the daily reason is not a daily limit', () async {
      status = 429;
      responseBody = <String, dynamic>{'error': 'rate_limited', 'retryAfterSeconds': 42, 'reason': 'rate_limit'};

      await expectLater(
        api.emailVerify(email: 'a@example.com', code: '123456', deviceId: 'd'),
        throwsA(isA<AuthRateLimitedException>().having((AuthRateLimitedException e) => e.dailyLimit, 'dailyLimit', false)),
      );
    });

    test('emailStart maps a 503 provider_unavailable to AuthUnavailableException', () async {
      status = 503;
      responseBody = <String, dynamic>{'error': 'provider_unavailable'};

      await expectLater(api.emailStart(email: 'a@example.com', requestId: 'r'), throwsA(isA<AuthUnavailableException>()));
    });

    test('emailVerify returns the session token and the account with its methods', () async {
      responseBody = signInBody();

      final SignInResult result = await api.emailVerify(email: 'a@example.com', code: '123456', deviceId: 'dev-1');

      expect(result.sessionToken, 'tok-1');
      expect(result.created, isTrue);
      expect(result.account.email, 'a@example.com');
      expect(result.account.methods.single.provider, 'email');
      expect(seen.single.body, <String, dynamic>{'email': 'a@example.com', 'code': '123456', 'deviceId': 'dev-1'});
    });

    test('emailVerify maps code_mismatch (with attemptsLeft) and code_expired', () async {
      status = 400;
      responseBody = <String, dynamic>{'error': 'code_mismatch', 'attemptsLeft': 3};
      await expectLater(
        api.emailVerify(email: 'a@example.com', code: '000000', deviceId: 'd'),
        throwsA(isA<AuthCodeException>()
            .having((AuthCodeException e) => e.expired, 'expired', false)
            .having((AuthCodeException e) => e.attemptsLeft, 'attemptsLeft', 3)),
      );

      responseBody = <String, dynamic>{'error': 'code_expired'};
      await expectLater(
        api.emailVerify(email: 'a@example.com', code: '000000', deviceId: 'd'),
        throwsA(isA<AuthCodeException>().having((AuthCodeException e) => e.expired, 'expired', true)),
      );
    });
  });

  group('google, handoff', () {
    test('signInWithGoogle exchanges an ID token', () async {
      responseBody = signInBody();

      final SignInResult result = await api.signInWithGoogle(idToken: 'id-tok', deviceId: 'dev-1');

      expect(result.sessionToken, 'tok-1');
      expect(seen.single.path, '/auth/google');
      expect(seen.single.body, <String, dynamic>{'idToken': 'id-tok', 'deviceId': 'dev-1'});
    });

    test('redeemHandoff sends the handoff with its PKCE verifier; handoff_invalid is typed', () async {
      responseBody = signInBody();
      await api.redeemHandoff(handoff: 'h-1', codeVerifier: 'v-1', deviceId: 'dev-1');
      expect(seen.single.path, '/auth/handoff');
      expect(seen.single.body, <String, dynamic>{'handoff': 'h-1', 'codeVerifier': 'v-1', 'deviceId': 'dev-1'});

      status = 400;
      responseBody = <String, dynamic>{'error': 'handoff_invalid'};
      await expectLater(api.redeemHandoff(handoff: 'h', codeVerifier: 'v', deviceId: 'd'), throwsA(isA<AuthHandoffException>()));
    });

    test('beginWebSignIn asks the server to start and returns the provider URL it redirects to', () async {
      status = 302;
      redirectTo = 'https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize?state=s1';

      final Uri url = await api.beginWebSignIn('microsoft', codeChallenge: 'chal');

      expect(url.host, 'login.microsoftonline.com');
      expect(url.queryParameters['state'], 's1');
      expect(seen.single.method, 'GET');
      expect(seen.single.path, '/auth/web/microsoft/start?purpose=app&codeChallenge=chal');
    });

    test('beginWebSignIn maps a provider that is not set up (503) to AuthUnavailableException', () async {
      status = 503;
      responseBody = <String, dynamic>{'error': 'provider_unavailable'};

      await expectLater(api.beginWebSignIn('amazon', codeChallenge: 'chal'), throwsA(isA<AuthUnavailableException>()));
    });

    test('beginWebSignIn with no connection is AuthOfflineException', () async {
      final AuthApi offline = AuthApi(baseUrl: 'http://127.0.0.1:1');

      await expectLater(offline.beginWebSignIn('amazon', codeChallenge: 'c'), throwsA(isA<AuthOfflineException>()));
    });

    test('beginWebSignIn refuses a redirect to a host that is not a known sign-in provider', () async {
      for (final String location in <String>[
        'https://evil.example.com/authorize?state=s1',
        'http://login.microsoftonline.com/consumers/oauth2/v2.0/authorize',
        'https://login.microsoftonline.com.evil.example/authorize',
        'com.humpopgaming.foodmanager.auth://callback',
      ]) {
        status = 302;
        redirectTo = location;
        await expectLater(api.beginWebSignIn('microsoft', codeChallenge: 'c'), throwsA(isA<AuthUnexpectedRedirectException>()),
            reason: location);
      }
    });

    test('beginWebSignIn accepts the Microsoft and Amazon sign-in hosts over https', () async {
      for (final String location in <String>[
        'https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize?state=s',
        'https://www.amazon.com/ap/oa?state=s',
        'https://na.account.amazon.com/ap/oa?state=s',
      ]) {
        status = 302;
        redirectTo = location;
        final Uri url = await api.beginWebSignIn('amazon', codeChallenge: 'c');
        expect(url.toString(), location);
      }
    });

    test('a TLS failure is AuthTlsException (reported), not an offline message', () async {
      // TLS spoken to a plain-HTTP server fails the handshake: the same failure class as a bad
      // certificate or a man in the middle.
      final AuthApi tls = AuthApi(baseUrl: 'https://127.0.0.1:${server.port}');

      await expectLater(tls.beginWebSignIn('amazon', codeChallenge: 'c'), throwsA(isA<AuthTlsException>()));
      await expectLater(tls.listMethods(sessionToken: 't'), throwsA(isA<AuthTlsException>()));
    });

    test('webStartUri carries the provider, purpose app and the PKCE challenge', () {
      final Uri uri = api.webStartUri('microsoft', codeChallenge: 'chal');

      expect(uri.path, '/auth/web/microsoft/start');
      expect(uri.queryParameters, <String, String>{'purpose': 'app', 'codeChallenge': 'chal'});
    });
  });

  group('sign-in methods', () {
    test('listMethods uses the bearer token', () async {
      responseBody = <String, dynamic>{
        'methods': <dynamic>[
          <String, dynamic>{'id': 'm1', 'provider': 'google', 'email': 'g@example.com', 'addedAt': '2026-10-10T10:00:00Z'},
        ],
      };

      final List<SignInMethodInfo> methods = await api.listMethods(sessionToken: 'tok');

      expect(methods.single.label, 'Google · g@example.com');
      expect(seen.single.authorization, 'Bearer tok');
      expect(seen.single.path, '/users/me/sign-in-methods');
    });

    test('addEmailMethod returns the new list on 201', () async {
      status = 201;
      responseBody = <String, dynamic>{
        'methods': <dynamic>[
          <String, dynamic>{'id': 'm1', 'provider': 'email', 'email': 'a@example.com'},
          <String, dynamic>{'id': 'm2', 'provider': 'email', 'email': 'b@example.com'},
        ],
      };

      final AddMethodResult result = await api.addEmailMethod(sessionToken: 'tok', email: 'b@example.com', code: '123456');

      expect(result.needsMerge, isFalse);
      expect(result.methods, hasLength(2));
      expect(seen.single.path, '/users/me/sign-in-methods/email/verify');
      expect(seen.single.body, <String, dynamic>{'email': 'b@example.com', 'code': '123456'});
    });

    test('a 409 belongs_to_other_account is parsed into a MergeOffer', () async {
      status = 409;
      responseBody = <String, dynamic>{
        'error': 'belongs_to_other_account',
        'mergeTicket': 'ticket-1',
        'otherAccount': <String, dynamic>{'email': 'y@example.com', 'providers': <String>['amazon'], 'alexaLinked': true, 'hasVoiceList': true},
        'currentAccount': <String, dynamic>{'alexaLinked': false, 'hasVoiceList': false},
      };

      final AddMethodResult result = await api.addGoogleMethod(sessionToken: 'tok', idToken: 'id');

      expect(result.needsMerge, isTrue);
      final MergeOffer offer = result.mergeOffer!;
      expect(offer.ticket, 'ticket-1');
      expect(offer.otherEmail, 'y@example.com');
      expect(offer.otherProviders, <String>['amazon']);
      expect(offer.otherAlexaLinked, isTrue);
      expect(offer.currentAlexaLinked, isFalse);
      expect(offer.currentWins, isFalse);
    });

    test('addWebMethod sends the handoff and verifier', () async {
      status = 201;
      responseBody = <String, dynamic>{'methods': <dynamic>[]};
      await api.addWebMethod(sessionToken: 'tok', handoff: 'h', codeVerifier: 'v');
      expect(seen.single.path, '/users/me/sign-in-methods/web');
      expect(seen.single.body, <String, dynamic>{'handoff': 'h', 'codeVerifier': 'v'});
    });

    test('removeMethod maps a 503 try_again to AuthBusyException with the Retry-After seconds, not unavailable', () async {
      status = 503;
      retryAfterHeader = '2';
      responseBody = <String, dynamic>{'error': 'try_again'};

      await expectLater(
        api.removeMethod(sessionToken: 'tok', provider: 'email', methodId: 'm1'),
        throwsA(isA<AuthBusyException>().having((AuthBusyException e) => e.retryAfterSeconds, 'retryAfter', 2)),
      );
    });

    test('a 503 try_again without a usable Retry-After falls back to a few seconds', () async {
      status = 503;
      retryAfterHeader = 'soon';
      responseBody = <String, dynamic>{'error': 'try_again'};

      await expectLater(
        api.removeMethod(sessionToken: 'tok', provider: 'email', methodId: 'm1'),
        throwsA(isA<AuthBusyException>().having((AuthBusyException e) => e.retryAfterSeconds, 'retryAfter', 5)),
      );
    });

    test('removeMethod deletes by provider and id; 409 last_method is typed', () async {
      status = 204;
      responseBody = '';
      await api.removeMethod(sessionToken: 'tok', provider: 'email', methodId: 'm2');
      expect(seen.single.method, 'DELETE');
      expect(seen.single.path, '/users/me/sign-in-methods/email/m2');

      status = 409;
      responseBody = <String, dynamic>{'error': 'last_method'};
      await expectLater(
        api.removeMethod(sessionToken: 'tok', provider: 'email', methodId: 'm1'),
        throwsA(isA<AuthLastMethodException>()),
      );
    });

    test('merge posts the ticket and returns the merged methods', () async {
      responseBody = <String, dynamic>{
        'methods': <dynamic>[
          <String, dynamic>{'id': 'm1', 'provider': 'email', 'email': 'x@example.com'},
          <String, dynamic>{'id': 'm2', 'provider': 'email', 'email': 'y@example.com'},
        ],
        'alexaLinked': false,
        'designatedHouseholdId': null,
      };

      final List<SignInMethodInfo> methods = await api.merge(sessionToken: 'tok', mergeTicket: 'ticket-1');

      expect(methods, hasLength(2));
      expect(seen.single.path, '/users/me/merge');
      expect(seen.single.body, <String, dynamic>{'mergeTicket': 'ticket-1'});
    });

    test('a 401 is AuthUnauthorizedException (the session token was revoked)', () async {
      status = 401;
      responseBody = <String, dynamic>{'title': 'Invalid or revoked session token.'};
      await expectLater(api.listMethods(sessionToken: 'stale'), throwsA(isA<AuthUnauthorizedException>()));
    });
  });

  group('failure modes', () {
    test('a closed port is AuthOfflineException', () async {
      final AuthApi offline = AuthApi(baseUrl: 'http://127.0.0.1:1');
      await expectLater(offline.emailStart(email: 'a@example.com', requestId: 'r'), throwsA(isA<AuthOfflineException>()));
    });

    test('a request slower than the timeout is AuthOfflineException', () async {
      delay = const Duration(seconds: 2);
      final AuthApi impatient = AuthApi(baseUrl: 'http://127.0.0.1:${server.port}', timeout: const Duration(milliseconds: 200));
      await expectLater(impatient.emailStart(email: 'a@example.com', requestId: 'r'), throwsA(isA<AuthOfflineException>()));
    });

    test('a non-JSON success body is a FormatException (reported, not offline)', () async {
      responseBody = 'not json at all';
      await expectLater(api.listMethods(sessionToken: 'tok'), throwsA(isA<FormatException>()));
    });

    test('another server error is AuthApiException carrying the status', () async {
      status = 500;
      responseBody = <String, dynamic>{'title': 'boom'};
      await expectLater(
        api.listMethods(sessionToken: 'tok'),
        throwsA(isA<AuthApiException>().having((AuthApiException e) => e.statusCode, 'status', 500)),
      );
    });
  });
}
