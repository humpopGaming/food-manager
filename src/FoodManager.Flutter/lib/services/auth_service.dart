import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/signed_in_account.dart';
import 'auth_api.dart';
import 'error_reporting_service.dart' show ErrorReporter;
import 'session_token_store.dart';
import 'signed_in_account_store.dart';

/// Why an [AuthResult] is not [AuthResult.ok]. Pages map these to messages; none carries user data.
enum AuthFailure {
  /// No connection, or no answer in time. Shown as "No connection..." with Retry; never reported.
  offline,

  /// Too many codes asked for, or the resend cooldown is running. See [AuthResult.retryAfterSeconds].
  rateLimited,

  /// The address was not accepted.
  invalidAddress,

  /// This method is not available right now (not set up on the server, or the email could not be sent).
  unavailable,

  /// The code is wrong; see [AuthResult.attemptsLeft].
  codeMismatch,

  /// The code expired, was used, or died after too many guesses: ask for a new one.
  codeExpired,

  /// The user closed the provider's sign-in. Not an error.
  cancelled,

  /// Something unexpected; already reported through the error reporter.
  failed,
}

/// The outcome of an [AuthService] action. A value, never an exception, so pages only bind.
class AuthResult {
  const AuthResult.success({this.mergeOffer}) : failure = null, retryAfterSeconds = null, attemptsLeft = null;
  const AuthResult.failure(AuthFailure this.failure, {this.retryAfterSeconds, this.attemptsLeft}) : mergeOffer = null;

  final AuthFailure? failure;
  final int? retryAfterSeconds;
  final int? attemptsLeft;

  /// Set when an add-method action proved a method that belongs to another account (see [MergeOffer]).
  final MergeOffer? mergeOffer;

  bool get ok => failure == null;
}

/// Everything the app needs to know about "who am I signed in as" (spec 030): the signed-in
/// account (a [ValueListenable] every view binds to), email-code sign-in, and sign out. Lives in
/// `lib/services` per Principle II; pages bind only.
///
/// The session token is held only in [SessionTokenStore] (secure storage). The account details are
/// cached in [SignedInAccountStore] purely so they can be shown offline.
class AuthService {
  AuthService({
    required AuthApi api,
    required SessionTokenStore sessionTokenStore,
    required SignedInAccountStore accountStore,
    required Future<String> Function() deviceId,
    ErrorReporter? onError,
    DateTime Function()? now,
  })  : _api = api,
        _tokens = sessionTokenStore,
        _cache = accountStore,
        _deviceId = deviceId,
        _onError = onError,
        _now = now ?? DateTime.now;

  static const Duration resendCooldown = Duration(seconds: 60);
  static const Uuid _uuid = Uuid();

  final AuthApi _api;
  final SessionTokenStore _tokens;
  final SignedInAccountStore _cache;
  final Future<String> Function() _deviceId;
  final ErrorReporter? _onError;
  final DateTime Function() _now;

  final ValueNotifier<SignedInAccount?> _account = ValueNotifier<SignedInAccount?>(null);

  /// The signed-in account, or null when signed out. Only this service writes it.
  ValueListenable<SignedInAccount?> get account => _account;

  /// One request id per address entry: reused while attempts fail (so a retry over a slow network
  /// cannot send a second email), dropped once the server accepted a send (so Resend asks for a new code).
  final Map<String, String> _pendingRequestIds = <String, String>{};
  final Map<String, DateTime> _lastSentAt = <String, DateTime>{};

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  /// Restores the cached account before the first frame. Only trusted while a session token exists.
  Future<void> hydrate() async {
    if (_account.value != null) return;
    try {
      if (await _tokens.readSessionToken() == null) return;
      final SignedInAccount? cached = await _cache.read();
      if (cached != null && _account.value == null) _account.value = cached;
    } catch (_) {
      /* unreadable cache or secure storage: stay signed out here; the server is the authority */
    }
  }

  /// The session token, or null when signed out.
  Future<String?> sessionToken() => _tokens.readSessionToken();

  /// Forgets the account locally: token, cache and the published value.
  Future<void> signOut() async {
    final bool hadAccount = _account.value != null;
    _account.value = null;
    _pendingRequestIds.clear();
    _lastSentAt.clear();
    try {
      await _tokens.clearSessionToken();
    } catch (error, stack) {
      _onError?.call(error, stack, 'auth.clear_session_token');
    }
    // The cache is only ever written by a sign-in through this service, so there is nothing to
    // clear (and no file to touch) when none happened in this session.
    if (!hadAccount) return;
    try {
      await _cache.clear();
    } catch (error, stack) {
      _onError?.call(error, stack, 'auth.clear_account_cache');
    }
  }

  // ── Email code ─────────────────────────────────────────────────────────────

  /// Seconds left before a code may be requested again for [email] (0 when allowed now).
  int resendSecondsRemaining(String email) {
    final DateTime? sent = _lastSentAt[_normalise(email)];
    if (sent == null) return 0;
    final int left = resendCooldown.inSeconds - _now().difference(sent).inSeconds;
    return left > 0 ? left : 0;
  }

  /// Forgets the pending request id for [email] (the user went back and is entering an address afresh).
  void resetEmailEntry(String email) => _pendingRequestIds.remove(_normalise(email));

  Future<AuthResult> startEmailCode(String email) async {
    final String key = _normalise(email);
    final int wait = resendSecondsRemaining(email);
    if (wait > 0) return AuthResult.failure(AuthFailure.rateLimited, retryAfterSeconds: wait);

    final String requestId = _pendingRequestIds.putIfAbsent(key, _uuid.v4);
    try {
      await _api.emailStart(email: email.trim(), requestId: requestId);
      _pendingRequestIds.remove(key);
      _lastSentAt[key] = _now();
      return const AuthResult.success();
    } on AuthOfflineException {
      return const AuthResult.failure(AuthFailure.offline);
    } on AuthRateLimitedException catch (e) {
      return AuthResult.failure(AuthFailure.rateLimited, retryAfterSeconds: e.retryAfterSeconds);
    } on AuthUnavailableException {
      return const AuthResult.failure(AuthFailure.unavailable);
    } on AuthApiException catch (e) {
      if (e.statusCode == 400) return const AuthResult.failure(AuthFailure.invalidAddress);
      return _unexpected(e, 'auth.email_code');
    } catch (error, stack) {
      return _unexpected(error, 'auth.email_code', stack);
    }
  }

  /// Checks the code and, when right, signs in: stores the session token and publishes the account.
  Future<AuthResult> verifyEmailCode(String email, String code) async {
    try {
      final SignInResult result =
          await _api.emailVerify(email: email.trim(), code: code.trim(), deviceId: await _deviceId());
      await _completeSignIn(result);
      _pendingRequestIds.remove(_normalise(email));
      return const AuthResult.success();
    } on AuthOfflineException {
      return const AuthResult.failure(AuthFailure.offline);
    } on AuthCodeException catch (e) {
      return e.expired
          ? const AuthResult.failure(AuthFailure.codeExpired)
          : AuthResult.failure(AuthFailure.codeMismatch, attemptsLeft: e.attemptsLeft);
    } on AuthUnavailableException {
      return const AuthResult.failure(AuthFailure.unavailable);
    } catch (error, stack) {
      return _unexpected(error, 'auth.email_code', stack);
    }
  }

  // ── Internals ──────────────────────────────────────────────────────────────

  Future<void> _completeSignIn(SignInResult result) async {
    await _tokens.writeSessionToken(result.sessionToken);
    _account.value = result.account;
    try {
      await _cache.write(result.account);
    } catch (error, stack) {
      // The cache only serves offline display; the sign-in itself succeeded.
      _onError?.call(error, stack, 'auth.cache_account');
    }
  }

  AuthResult _unexpected(Object error, String area, [StackTrace? stack]) {
    _onError?.call(error, stack, area);
    return const AuthResult.failure(AuthFailure.failed);
  }

  static String _normalise(String email) => email.trim().toLowerCase();

  void dispose() => _account.dispose();
}
