import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../models/signed_in_account.dart';
import 'api_config.dart';

const String _devHost = '10.0.2.2';

/// Where the server may send the app's browser tab: the Microsoft (consumers) and Login with
/// Amazon authorisation pages.
const Set<String> _providerHosts = <String>{
  'login.microsoftonline.com',
  'www.amazon.com',
  'na.account.amazon.com',
};

/// The request could not reach the server in time: no connection, a refused or reset connection,
/// or no answer within the timeout. Expected on a phone; never reported as an error (CLAUDE.md,
/// "Error reporting"), and always shown to the user as an offline message with Retry.
class AuthOfflineException implements Exception {
  const AuthOfflineException([this.cause]);
  final Object? cause;

  @override
  String toString() => 'AuthOfflineException(${cause.runtimeType})';
}

/// The TLS handshake failed (a bad or untrusted certificate, or something in the middle). Unlike
/// "no connection" this is not expected on a phone, so it is reported rather than hidden, and the
/// message carries nothing but the type.
class AuthTlsException implements Exception {
  const AuthTlsException();

  @override
  String toString() => 'AuthTlsException';
}

/// `beginWebSignIn` was sent somewhere other than a known sign-in provider. Carries the host only.
class AuthUnexpectedRedirectException implements Exception {
  const AuthUnexpectedRedirectException(this.host);
  final String host;

  @override
  String toString() => 'AuthUnexpectedRedirectException($host)';
}

/// The server answered with a non-2xx status. [error] is its machine code (`code_expired`, ...)
/// when the body had one.
class AuthApiException implements Exception {
  const AuthApiException({required this.statusCode, this.error, this.body = ''});
  final int statusCode;
  final String? error;
  final String body;

  // The body is deliberately left out: it can echo what the user typed.
  @override
  String toString() => 'AuthApiException($statusCode${error == null ? '' : ', $error'})';
}

/// 401: the session token was revoked or is unknown.
class AuthUnauthorizedException extends AuthApiException {
  const AuthUnauthorizedException({super.body}) : super(statusCode: 401);
}

/// 429: too many codes asked for. [retryAfterSeconds] says when to try again.
class AuthRateLimitedException extends AuthApiException {
  const AuthRateLimitedException({required this.retryAfterSeconds, this.dailyLimit = false, super.body})
      : super(statusCode: 429, error: 'rate_limited');
  final int retryAfterSeconds;

  /// The address's (or this device's) daily wrong-guess budget is spent: "try again tomorrow", not a wait.
  final bool dailyLimit;
}

/// 503: the method is not set up on the server (or the email could not be sent).
class AuthUnavailableException extends AuthApiException {
  const AuthUnavailableException({super.error, super.body}) : super(statusCode: 503);
}

/// 503 `try_again`: the server was briefly too busy and changed nothing, so the same request can
/// simply be repeated. [retryAfterSeconds] is the server's `Retry-After` (a few seconds if absent).
class AuthBusyException extends AuthApiException {
  const AuthBusyException({this.retryAfterSeconds = 5, super.body}) : super(statusCode: 503, error: 'try_again');
  final int retryAfterSeconds;
}

/// 400 `code_mismatch` or `code_expired` on an email code check.
class AuthCodeException extends AuthApiException {
  const AuthCodeException({required this.expired, this.attemptsLeft = 0, super.body})
      : super(statusCode: 400, error: expired ? 'code_expired' : 'code_mismatch');

  /// The code is gone (expired, used, or dead after too many guesses): ask for a new one.
  final bool expired;

  /// Guesses left before the code dies; meaningful when [expired] is false.
  final int attemptsLeft;
}

/// 400 `handoff_invalid`: the browser sign-in result was already used, expired, or does not match.
class AuthHandoffException extends AuthApiException {
  const AuthHandoffException({super.body}) : super(statusCode: 400, error: 'handoff_invalid');
}

/// 409 `last_method`: the only sign-in method cannot be removed.
class AuthLastMethodException extends AuthApiException {
  const AuthLastMethodException({super.body}) : super(statusCode: 409, error: 'last_method');
}

/// 400 `ticket_invalid`: the merge confirmation expired or was already used.
class AuthTicketException extends AuthApiException {
  const AuthTicketException({super.body}) : super(statusCode: 400, error: 'ticket_invalid');
}

/// HTTP client for the spec 030 sign-in endpoints (contracts/auth-api.md). Plain `dart:io`
/// `HttpClient`, like every other service here. Every call times out after [timeout] (15 s) and
/// turns any connectivity failure into [AuthOfflineException]. Neither addresses, codes nor tokens
/// are ever put into an exception message.
class AuthApi {
  AuthApi({String baseUrl = apiBaseUrl, this.timeout = const Duration(seconds: 15)})
      : _baseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

  final String _baseUrl;
  final Duration timeout;

  // ── Sign in ────────────────────────────────────────────────────────────────

  /// Asks the server to email a code. Returns how long the client should wait before offering a resend.
  Future<int> emailStart({required String email, required String requestId}) async {
    final Map<String, dynamic> j = await _send('POST', '/auth/email/start',
        body: <String, dynamic>{'email': email, 'requestId': requestId});
    return (j['resendAfterSeconds'] as num?)?.toInt() ?? 60;
  }

  Future<SignInResult> emailVerify({required String email, required String code, required String deviceId}) async =>
      _signIn(await _send('POST', '/auth/email/verify',
          body: <String, dynamic>{'email': email, 'code': code, 'deviceId': deviceId}));

  Future<SignInResult> signInWithGoogle({required String idToken, required String deviceId}) async =>
      _signIn(await _send('POST', '/auth/google', body: <String, dynamic>{'idToken': idToken, 'deviceId': deviceId}));

  Future<SignInResult> redeemHandoff({required String handoff, required String codeVerifier, required String deviceId}) async =>
      _signIn(await _send('POST', '/auth/handoff',
          body: <String, dynamic>{'handoff': handoff, 'codeVerifier': codeVerifier, 'deviceId': deviceId}));

  /// The browser URL that starts a Microsoft or Amazon sign-in for the app. The server sends the
  /// user to the provider, then back to the app's `com.humpopgaming.foodmanager.auth://callback`
  /// with a one-time handoff.
  Uri webStartUri(String provider, {required String codeChallenge}) =>
      Uri.parse('$_baseUrl/auth/web/$provider/start').replace(
        queryParameters: <String, String>{'purpose': 'app', 'codeChallenge': codeChallenge},
      );

  /// Starts a Microsoft or Amazon sign-in on the server and returns the provider's own login URL,
  /// ready to open in a browser tab. Doing this first (rather than opening the server's start URL
  /// in the tab) means a provider that is not set up (503) or a missing connection is reported by
  /// the app straight away, instead of the user staring at an error page in a browser tab.
  Future<Uri> beginWebSignIn(String provider, {required String codeChallenge}) async {
    final Uri start = webStartUri(provider, codeChallenge: codeChallenge);
    final HttpClient client = HttpClient()..connectionTimeout = timeout;
    if (kDebugMode) {
      client.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request = await client.getUrl(start).timeout(timeout);
      request.followRedirects = false;
      final HttpClientResponse response = await request.close().timeout(timeout);
      final String text = await utf8.decoder.bind(response).join().timeout(timeout);
      final String? location = response.headers.value(HttpHeaders.locationHeader);
      if (response.statusCode >= 300 && response.statusCode < 400 && location != null) {
        final Uri target = Uri.parse(location);
        // Only ever open a known provider's login page in the user's browser.
        if (target.scheme != 'https' || !_providerHosts.contains(target.host)) {
          throw AuthUnexpectedRedirectException(target.host);
        }
        return target;
      }
      throw _errorFor(response.statusCode, text);
    } on SocketException catch (e) {
      throw AuthOfflineException(e);
    } on TimeoutException catch (e) {
      throw AuthOfflineException(e);
    } on HandshakeException {
      throw const AuthTlsException();
    } on HttpException catch (e) {
      throw AuthOfflineException(e);
    } finally {
      client.close(force: true);
    }
  }

  // ── Sign-in methods (bearer) ───────────────────────────────────────────────

  Future<List<SignInMethodInfo>> listMethods({required String sessionToken}) async =>
      _methods(await _send('GET', '/users/me/sign-in-methods', bearer: sessionToken));

  Future<AddMethodResult> addGoogleMethod({required String sessionToken, required String idToken}) =>
      _add('/users/me/sign-in-methods/google', sessionToken, <String, dynamic>{'idToken': idToken});

  Future<AddMethodResult> addEmailMethod({required String sessionToken, required String email, required String code}) =>
      _add('/users/me/sign-in-methods/email/verify', sessionToken, <String, dynamic>{'email': email, 'code': code});

  Future<AddMethodResult> addWebMethod({required String sessionToken, required String handoff, required String codeVerifier}) =>
      _add('/users/me/sign-in-methods/web', sessionToken, <String, dynamic>{'handoff': handoff, 'codeVerifier': codeVerifier});

  Future<void> removeMethod({required String sessionToken, required String provider, required String methodId}) async {
    await _send('DELETE', '/users/me/sign-in-methods/$provider/$methodId', bearer: sessionToken);
  }

  Future<List<SignInMethodInfo>> merge({required String sessionToken, required String mergeTicket}) async =>
      _methods(await _send('POST', '/users/me/merge', bearer: sessionToken, body: <String, dynamic>{'mergeTicket': mergeTicket}));

  // ── Internals ──────────────────────────────────────────────────────────────

  Future<AddMethodResult> _add(String path, String sessionToken, Map<String, dynamic> body) async {
    try {
      return AddMethodResult.added(_methods(await _send('POST', path, bearer: sessionToken, body: body)));
    } on _MergeConflict catch (conflict) {
      return AddMethodResult.merge(MergeOffer.fromJson(conflict.json));
    }
  }

  SignInResult _signIn(Map<String, dynamic> j) => SignInResult(
        sessionToken: j['sessionToken'] as String,
        account: SignedInAccount.fromJson(j['account'] as Map<String, dynamic>),
        created: (j['created'] as bool?) ?? false,
      );

  List<SignInMethodInfo> _methods(Map<String, dynamic> j) => ((j['methods'] as List<dynamic>?) ?? <dynamic>[])
      .map((dynamic m) => SignInMethodInfo.fromJson(m as Map<String, dynamic>))
      .toList();

  Future<Map<String, dynamic>> _send(String method, String path, {Map<String, dynamic>? body, String? bearer}) async {
    final HttpClient client = HttpClient()..connectionTimeout = timeout;
    if (kDebugMode) {
      client.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request = await client.openUrl(method, Uri.parse('$_baseUrl$path')).timeout(timeout);
      if (bearer != null) request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final HttpClientResponse response = await request.close().timeout(timeout);
      final String text = await utf8.decoder.bind(response).join().timeout(timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return text.isEmpty ? <String, dynamic>{} : jsonDecode(text) as Map<String, dynamic>;
      }
      throw _errorFor(response.statusCode, text, retryAfter: response.headers.value(HttpHeaders.retryAfterHeader));
    } on SocketException catch (e) {
      throw AuthOfflineException(e);
    } on TimeoutException catch (e) {
      throw AuthOfflineException(e);
    } on HandshakeException {
      throw const AuthTlsException();
    } on HttpException catch (e) {
      throw AuthOfflineException(e);
    } finally {
      client.close(force: true);
    }
  }

  Object _errorFor(int status, String text, {String? retryAfter}) {
    Map<String, dynamic>? json;
    try {
      final Object? decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {
      json = null;
    }
    final String? error = json?['error'] as String?;

    switch (status) {
      case 401:
        return AuthUnauthorizedException(body: text);
      case 429:
        return AuthRateLimitedException(
          retryAfterSeconds: (json?['retryAfterSeconds'] as num?)?.toInt() ?? 60,
          dailyLimit: json?['reason'] == 'daily_limit',
          body: text,
        );
      case 503:
        if (error == 'try_again') {
          final int? seconds = int.tryParse(retryAfter ?? '');
          return AuthBusyException(retryAfterSeconds: seconds != null && seconds > 0 ? seconds : 5, body: text);
        }
        return AuthUnavailableException(error: error, body: text);
      case 400:
        if (error == 'code_mismatch') {
          return AuthCodeException(expired: false, attemptsLeft: (json?['attemptsLeft'] as num?)?.toInt() ?? 0, body: text);
        }
        if (error == 'code_expired') return AuthCodeException(expired: true, body: text);
        if (error == 'handoff_invalid') return AuthHandoffException(body: text);
        if (error == 'ticket_invalid') return AuthTicketException(body: text);
        break;
      case 409:
        if (error == 'last_method') return AuthLastMethodException(body: text);
        if (error == 'belongs_to_other_account' && json != null) return _MergeConflict(json);
        break;
    }
    return AuthApiException(statusCode: status, error: error, body: text);
  }
}

/// Internal: lets [AuthApi._add] turn a 409 into a [MergeOffer] without exposing a throwing path.
class _MergeConflict implements Exception {
  _MergeConflict(this.json);
  final Map<String, dynamic> json;
}
