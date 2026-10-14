import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:uuid/uuid.dart';

import '../models/signed_in_account.dart';
import 'auth_api.dart';
import 'error_reporting_service.dart' show ErrorReporter;
import 'google_sign_in_service.dart';
import 'session_token_store.dart';
import 'signed_in_account_store.dart';
import 'web_auth_client.dart';

/// Why an [AuthResult] is not [AuthResult.ok]. Pages map these to messages; none carries user data.
enum AuthFailure {
  /// No connection, or no answer in time. Shown as "No connection..." with Retry; never reported.
  offline,

  /// Too many codes asked for, or the resend cooldown is running. See [AuthResult.retryAfterSeconds].
  rateLimited,

  /// The daily wrong-guess budget for entering codes is spent: try again tomorrow, or use another
  /// sign-in method. Not an error; never reported.
  dailyLimit,

  /// The server was briefly too busy and changed nothing (503 `try_again`): the same action can be
  /// repeated after [AuthResult.retryAfterSeconds]. Not an error; never reported.
  busy,

  /// The address was not accepted.
  invalidAddress,

  /// This method is not available right now (not set up on the server).
  unavailable,

  /// The server could not email a code to this address (503 `send_failed`). Distinct from
  /// [unavailable] so the user is told it is about this address, and can pick another method.
  /// Not reported here: the server logs and alarms on it.
  sendFailed,

  /// The code is wrong; see [AuthResult.attemptsLeft].
  codeMismatch,

  /// The code expired, was used, or died after too many guesses: ask for a new one.
  codeExpired,

  /// The user closed the provider's sign-in. Not an error.
  cancelled,

  /// Something unexpected; already reported through the error reporter.
  failed,

  /// The action needs a signed-in account and there is none (or the server no longer accepts the
  /// session token, in which case the app has signed itself out locally).
  signedOut,

  /// The only sign-in method cannot be removed.
  lastMethod,

  /// The method just proved belongs to another Food Manager account; see [AuthResult.mergeOffer].
  mergeRequired,

  /// The merge confirmation expired or was already used.
  ticketInvalid,
}

/// The outcome of an [AuthService] action. A value, never an exception, so pages only bind.
class AuthResult {
  const AuthResult.success()
      : failure = null,
        retryAfterSeconds = null,
        attemptsLeft = null,
        mergeOffer = null;
  const AuthResult.failure(AuthFailure this.failure, {this.retryAfterSeconds, this.attemptsLeft}) : mergeOffer = null;

  /// Adding a method found it belongs to another account. Not an error: the user decides whether to merge.
  const AuthResult.mergeRequired(MergeOffer this.mergeOffer)
      : failure = AuthFailure.mergeRequired,
        retryAfterSeconds = null,
        attemptsLeft = null;

  final AuthFailure? failure;
  final int? retryAfterSeconds;
  final int? attemptsLeft;

  /// Set with [AuthFailure.mergeRequired]: what would be merged (see [MergeOffer]).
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
    WebAuthClient? webAuthClient,
    GoogleSignInService? googleSignIn,
  })  : _web = webAuthClient ?? RealWebAuthClient(),
        _google = googleSignIn,
        _api = api,
        _tokens = sessionTokenStore,
        _cache = accountStore,
        _deviceId = deviceId,
        _onError = onError,
        _now = now ?? DateTime.now;

  static const Duration resendCooldown = Duration(seconds: 60);
  static const Uuid _uuid = Uuid();

  final AuthApi _api;
  final WebAuthClient _web;
  final GoogleSignInService? _google;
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
    } on AuthUnavailableException catch (e) {
      return AuthResult.failure(e.error == 'send_failed' ? AuthFailure.sendFailed : AuthFailure.unavailable);
    } on AuthApiException catch (e) {
      if (e.statusCode == 400 && e.error == null) return const AuthResult.failure(AuthFailure.invalidAddress);
      return _mapError(e, StackTrace.current, 'auth.email_code');
    } catch (error, stack) {
      return _mapError(error, stack, 'auth.email_code');
    }
  }

  /// Checks the code and, when right, signs in: stores the session token and publishes the account.
  /// With [addToAccount] the user is already signed in and the proven address is attached to that
  /// account instead (possibly answering [AuthFailure.mergeRequired]).
  Future<AuthResult> verifyEmailCode(String email, String code, {bool addToAccount = false}) async {
    try {
      if (addToAccount) {
        final String? token = await _tokens.readSessionToken();
        if (token == null) return const AuthResult.failure(AuthFailure.signedOut);
        final AddMethodResult added =
            await _api.addEmailMethod(sessionToken: token, email: email.trim(), code: code.trim());
        _pendingRequestIds.remove(_normalise(email));
        return await _applyAdd(added);
      }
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
    } on AuthUnauthorizedException {
      return await _sessionRejected();
    } catch (error, stack) {
      return _mapError(error, stack, 'auth.email_code');
    }
  }

  // ── Microsoft, Amazon (browser) and Google (native) ───────────────────────

  static const Set<String> _webProviders = <String>{SignInProvider.microsoft, SignInProvider.amazon};

  /// Signs in with Microsoft or Amazon: the server runs the provider's login in a browser tab and
  /// hands the result back to the app, redeemable only with this call's PKCE verifier. Nothing
  /// opens if the server can't be reached or the provider isn't set up, so the user sees the reason
  /// at once instead of an error page in a browser tab.
  Future<AuthResult> signInWithProvider(String provider, {bool addToAccount = false}) async {
    if (!_webProviders.contains(provider)) return const AuthResult.failure(AuthFailure.unavailable);
    try {
      final String? token = addToAccount ? await _tokens.readSessionToken() : null;
      if (addToAccount && token == null) return const AuthResult.failure(AuthFailure.signedOut);
      final _Handoff handoff = await _browserHandoff(provider);
      if (handoff.failure != null) return AuthResult.failure(handoff.failure!);
      if (token != null) {
        return await _applyAdd(await _api.addWebMethod(
            sessionToken: token, handoff: handoff.value!, codeVerifier: handoff.verifier));
      }
      final SignInResult result = await _api.redeemHandoff(
          handoff: handoff.value!, codeVerifier: handoff.verifier, deviceId: await _deviceId());
      await _completeSignIn(result);
      return const AuthResult.success();
    } catch (error, stack) {
      return _mapError(error, stack, 'auth.web_flow');
    }
  }

  /// Signs in with the device's Google account (the native picker), then exchanges its ID token
  /// for a session token.
  Future<AuthResult> signInWithGoogle({bool addToAccount = false}) async {
    final GoogleSignInService? google = _google;
    if (google == null) return const AuthResult.failure(AuthFailure.unavailable);
    try {
      final String? token = addToAccount ? await _tokens.readSessionToken() : null;
      if (addToAccount && token == null) return const AuthResult.failure(AuthFailure.signedOut);
      final account = await google.signIn();
      if (account == null) return const AuthResult.failure(AuthFailure.cancelled);
      final String? idToken = await google.idToken();
      if (idToken == null || idToken.isEmpty) return const AuthResult.failure(AuthFailure.failed);
      if (token != null) {
        return await _applyAdd(await _api.addGoogleMethod(sessionToken: token, idToken: idToken));
      }
      await _completeSignIn(await _api.signInWithGoogle(idToken: idToken, deviceId: await _deviceId()));
      return const AuthResult.success();
    } catch (error, stack) {
      return _mapError(error, stack, 'auth.google_sign_in');
    }
  }

  // ── Linked sign-in methods ─────────────────────────────────────────────────

  /// Fetches the account's methods from the server and publishes them (and caches them). Offline
  /// keeps whatever was published/cached; a rejected session token signs the app out locally.
  Future<AuthResult> refreshMethods() async {
    try {
      final String? token = await _tokens.readSessionToken();
      if (token == null) return const AuthResult.failure(AuthFailure.signedOut);
      await _publishMethods(await _api.listMethods(sessionToken: token));
      return const AuthResult.success();
    } catch (error, stack) {
      return _methodError(error, stack, 'auth.list_methods');
    }
  }

  /// Removes one sign-in method. The server refuses the last one ([AuthFailure.lastMethod]).
  Future<AuthResult> removeMethod(SignInMethodInfo method) async {
    try {
      final String? token = await _tokens.readSessionToken();
      if (token == null) return const AuthResult.failure(AuthFailure.signedOut);
      await _api.removeMethod(sessionToken: token, provider: method.provider, methodId: method.id);
      final SignedInAccount? current = _account.value;
      if (current != null) {
        await _publishMethods(current.methods.where((SignInMethodInfo m) => m.id != method.id).toList());
      }
      return const AuthResult.success();
    } catch (error, stack) {
      return _methodError(error, stack, 'auth.remove_method');
    }
  }

  /// Confirms a merge the user agreed to, after both identities were proven.
  Future<AuthResult> merge(MergeOffer offer) async {
    try {
      final String? token = await _tokens.readSessionToken();
      if (token == null) return const AuthResult.failure(AuthFailure.signedOut);
      await _publishMethods(await _api.merge(sessionToken: token, mergeTicket: offer.ticket));
      return const AuthResult.success();
    } catch (error, stack) {
      return _methodError(error, stack, 'auth.merge');
    }
  }

  Future<AuthResult> _applyAdd(AddMethodResult added) async {
    if (added.needsMerge) return AuthResult.mergeRequired(added.mergeOffer!);
    await _publishMethods(added.methods!);
    return const AuthResult.success();
  }

  Future<void> _publishMethods(List<SignInMethodInfo> methods) async {
    final SignedInAccount? current = _account.value;
    if (current == null) return;
    final SignedInAccount updated = SignedInAccount(email: current.email, name: current.name, methods: methods);
    _account.value = updated;
    try {
      await _cache.write(updated);
    } catch (error, stack) {
      _onError?.call(error, stack, 'auth.cache_account');
    }
  }

  /// A rejected session token (401): the server no longer knows this sign-in, so sign out locally.
  Future<AuthResult> _sessionRejected() async {
    await signOut();
    return const AuthResult.failure(AuthFailure.signedOut);
  }

  Future<AuthResult> _methodError(Object error, StackTrace stack, String area) async {
    if (error is AuthUnauthorizedException) return _sessionRejected();
    return _mapError(error, stack, area);
  }

  /// Users who signed in with Google before sign-in methods existed have a Google session but no
  /// session token. Quietly gets them one when online; offline (or any failure) leaves them exactly
  /// as they were, signed in through Google, and the next start or resume tries again.
  Future<void> restoreExistingGoogleSession() async {
    final GoogleSignInService? google = _google;
    if (google == null || google.currentAccount == null) return;
    try {
      if (await _tokens.readSessionToken() != null) return;
      final String? idToken = await google.idToken();
      if (idToken == null || idToken.isEmpty) return;
      await _completeSignIn(await _api.signInWithGoogle(idToken: idToken, deviceId: await _deviceId()));
    } catch (error, stack) {
      // Offline (or the server not ready): stay as they were and try again later, quietly.
      if (_isConnectivity(error) || error is AuthUnauthorizedException || error is AuthUnavailableException) return;
      _onError?.call(error, stack, 'auth.google_session');
    }
  }

  /// Steps shared by sign-in and add-method: PKCE, ask the server to start, run the browser tab,
  /// read the handoff from its callback.
  Future<_Handoff> _browserHandoff(String provider) async {
    final Pkce pkce = Pkce.generate();
    final Uri providerUrl = await _api.beginWebSignIn(provider, codeChallenge: pkce.challenge);
    final String callbackUrl;
    try {
      callbackUrl = await _web.authenticate(url: providerUrl, callbackScheme: appAuthCallbackScheme);
    } on WebAuthCancelledException {
      return _Handoff.failed(AuthFailure.cancelled);
    }
    final WebAuthCallback callback = WebAuthCallback.parse(callbackUrl);
    if (callback.handoff == null) {
      return _Handoff.failed(callback.error == 'cancelled' ? AuthFailure.cancelled : AuthFailure.failed);
    }
    return _Handoff(callback.handoff!, pkce.verifier);
  }

  /// One place that decides what is shown, and what is worth reporting: connectivity and expected
  /// server answers are not errors; anything else is reported with [area].
  AuthResult _mapError(Object error, StackTrace stack, String area) {
    if (_isConnectivity(error)) return const AuthResult.failure(AuthFailure.offline);
    if (error is AuthBusyException) {
      return AuthResult.failure(AuthFailure.busy, retryAfterSeconds: error.retryAfterSeconds);
    }
    if (error is AuthUnavailableException) return const AuthResult.failure(AuthFailure.unavailable);
    if (error is AuthRateLimitedException && error.dailyLimit) return const AuthResult.failure(AuthFailure.dailyLimit);
    if (error is AuthRateLimitedException) {
      return AuthResult.failure(AuthFailure.rateLimited, retryAfterSeconds: error.retryAfterSeconds);
    }
    if (error is AuthCodeException) {
      return error.expired
          ? const AuthResult.failure(AuthFailure.codeExpired)
          : AuthResult.failure(AuthFailure.codeMismatch, attemptsLeft: error.attemptsLeft);
    }
    if (error is AuthLastMethodException) return const AuthResult.failure(AuthFailure.lastMethod);
    if (error is AuthTicketException) return const AuthResult.failure(AuthFailure.ticketInvalid);
    if (error is AuthHandoffException || error is AuthUnauthorizedException) {
      return const AuthResult.failure(AuthFailure.failed);
    }
    return _unexpected(error, area, stack);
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

  /// A failure that is just "no usable connection": the API already maps its own, but a plugin
  /// (the Google account picker, the browser tab) can surface the raw platform error instead.
  static bool _isConnectivity(Object error) =>
      error is AuthOfflineException ||
      error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      (error is PlatformException && error.code == 'network_error');

  AuthResult _unexpected(Object error, String area, [StackTrace? stack]) {
    // No connection is normal on a phone: tell the user (offline + Retry), never report it.
    if (_isConnectivity(error)) return const AuthResult.failure(AuthFailure.offline);
    _onError?.call(error, stack, area);
    return const AuthResult.failure(AuthFailure.failed);
  }

  static String _normalise(String email) => email.trim().toLowerCase();

  void dispose() => _account.dispose();
}

/// The outcome of the browser steps: a one-time handoff plus the PKCE verifier it must be redeemed
/// with, or the reason it did not happen.
class _Handoff {
  _Handoff(String this.value, this.verifier) : failure = null;
  _Handoff.failed(AuthFailure this.failure)
      : value = null,
        verifier = '';

  final String? value;
  final String verifier;
  final AuthFailure? failure;
}
