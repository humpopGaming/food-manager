import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'analytics_service.dart';
import 'auth_service.dart';
import 'error_reporting_service.dart' show ErrorReporter;
import 'google_sign_in_service.dart';
import 'household_repository.dart';
import 'session_token_store.dart';
import 'voice_link_status_store.dart';

/// Starts a one-shot timer. A seam so tests fire the background retry by hand.
typedef RetryTimerFactory = Timer Function(Duration delay, void Function() callback);

bool _isConnectivityError(Object error) =>
    error is SocketException || error is TimeoutException || error is HandshakeException;

/// The states the guided connect journey can be in. There is no in-app launch of Alexa any more —
/// the user enables the skill themselves in the Alexa app, then taps the check-connection action,
/// which signs in with Google if needed and polls the server for that Google identity.
///
/// ```
///   idle ──confirmLink──► confirming ── linked ──► succeeded
///    ▲                        │
///    │                   not linked / sign-in or network error
///    │                        ▼
///    └──── beginConnect ── failed
/// ```
enum ConnectFlowState {
  /// No journey, or a journey reset to its instructions screen by
  /// [AlexaConnectionService.beginConnect].
  idle,

  /// A by-identity `/link-status/poll` call is in flight (signing in with Google first if needed).
  confirming,

  /// Terminal: linked, session token stored, designation applied.
  succeeded,

  /// Terminal: sign-in failed, the poll errored, or the link still isn't present.
  failed,
}

/// What [AlexaConnectionService.signOut] achieved. The device is always signed out locally.
enum SignOutResult {
  /// The server was told (or there was nothing to tell it).
  complete,

  /// The server could not be told — offline, or it rejected the credential. Any requested Alexa
  /// disconnect is still pending server-side.
  serverNotNotified,
}

/// An immutable snapshot of the connect journey. Value equality so the notifier does not wake
/// listeners for a no-op transition.
@immutable
class ConnectFlowStatus {
  const ConnectFlowStatus(this.state, {this.failureReason});

  final ConnectFlowState state;

  /// Set only when [state] is [ConnectFlowState.failed].
  final ConnectFailureReason? failureReason;

  bool get isTerminal =>
      state == ConnectFlowState.succeeded || state == ConnectFlowState.failed;

  bool get isBusy => state == ConnectFlowState.confirming;

  @override
  bool operator ==(Object other) =>
      other is ConnectFlowStatus && other.state == state && other.failureReason == failureReason;

  @override
  int get hashCode => Object.hash(state, failureReason);

  @override
  String toString() => 'ConnectFlowStatus($state${failureReason == null ? '' : ', $failureReason'})';
}

/// Thrown by [AlexaConnectionService.designateVoiceList] / [stopUsingVoiceList] when the device
/// has no Google identity — the calling page surfaces a "sign in first" message instead of
/// sending `''` as the id token and getting a confusing 401.
class AlexaNotSignedInException implements Exception {
  const AlexaNotSignedInException();
  @override
  String toString() => 'AlexaNotSignedInException';
}

/// Turns a raw exception from an Alexa/`FoodManager.Api` call into a message a user can act on,
/// without exposing exception internals (socket errors, stack traces) in the UI. The original
/// error is always logged via [debugPrint] first — visible in `flutter run` / `adb logcat`.
String friendlyAlexaError(Object error, {String where = 'Alexa'}) {
  debugPrint('[$where] $error');
  if (error is AlexaNotSignedInException) {
    return 'Sign in first to use Alexa.';
  }
  if (error is SocketException || error is HandshakeException) {
    return "Can't reach the Food Manager server. Check your connection and try again.";
  }
  if (error is TimeoutException) {
    return 'The Food Manager server took too long to respond. Try again.';
  }
  if (error is HouseholdRequestException) {
    if (error.statusCode == 401) {
      return 'Your sign-in was not accepted by the server. Try signing in again.';
    }
    if (error.statusCode == 403) {
      return 'Only the list owner can do that.';
    }
    return 'The Food Manager server returned an error (${error.statusCode}). Try again later.';
  }
  return 'Something went wrong. Try again.';
}

/// The per-list drawer's Alexa state (FR-024, data-model.md). Exactly four, exhaustive and
/// mutually exclusive by construction — which is what makes SC-002 (zero contradictions across
/// views) structural rather than a matter of careful coding.
enum DrawerAlexaState {
  /// Not linked → "Connect to Alexa".
  notConnected,

  /// Linked and *this* list is the voice list → "using this list" + "Stop using this list".
  thisList,

  /// Linked and *another* list is the voice list → "Alexa is using \"B\"" + "Use this list instead".
  otherList,

  /// Linked but no list chosen → "no list chosen yet" + "Use this list for Alexa".
  noListChosen,
}

/// Pure, widget-free derivation of a list drawer's Alexa state (FR-024). [listHouseholdId] is the
/// *list's* household GUID (`list.householdId`) — a list that has never been shared has none and
/// therefore can't be the designated one.
DrawerAlexaState drawerAlexaState(VoiceLinkStatus? status, String? listHouseholdId) {
  if (status == null || !status.alexaLinked) return DrawerAlexaState.notConnected;
  final String? designated = status.designatedHouseholdId;
  if (designated == null) return DrawerAlexaState.noListChosen;
  if (listHouseholdId != null && designated == listHouseholdId) return DrawerAlexaState.thisList;
  return DrawerAlexaState.otherList;
}

/// The single source of truth for Alexa connection state (research.md §7) **and** the single owner
/// of the connect-flow state machine.
///
/// Every view that shows Alexa state — each list drawer, `shopping_list_page`, `lists_home_page`,
/// `settings_page` — listens to [status] rather than fetching independently, so two screens can
/// never render different answers (SC-002).
///
/// Pages never assign [flow]; they call [beginConnect], [confirmLink] and [abandonFlow]
/// (constitution Principle II — pages bind, they never poke state).
class AlexaConnectionService {
  AlexaConnectionService({
    required HouseholdRepository householdRepository,
    required SessionTokenStore sessionTokenStore,
    required AnalyticsService analytics,
    GoogleSignInService? googleSignInService,
    VoiceLinkStatusStore? voiceLinkStatusStore,
    ErrorReporter? onError,
    AuthService? authService,
    RetryTimerFactory? retryTimer,
  })  : _onError = onError,
        _auth = authService,
        _retryTimerFactory = retryTimer ?? Timer.new,
        _household = householdRepository,
        _store = sessionTokenStore,
        _analytics = analytics,
        _googleSignIn = googleSignInService,
        _voiceStore = voiceLinkStatusStore ?? VoiceLinkStatusStore();

  final HouseholdRepository _household;
  final AuthService? _auth;
  final RetryTimerFactory _retryTimerFactory;
  final ErrorReporter? _onError;
  final SessionTokenStore _store;
  final AnalyticsService _analytics;
  final GoogleSignInService? _googleSignIn;
  final VoiceLinkStatusStore _voiceStore;

  /// The one status every view derives from. Null until the first [refresh] / [hydrate].
  final ValueNotifier<VoiceLinkStatus?> status = ValueNotifier<VoiceLinkStatus?>(null);

  final ValueNotifier<ConnectFlowStatus> _flow =
      ValueNotifier<ConnectFlowStatus>(const ConnectFlowStatus(ConnectFlowState.idle));

  /// The connect journey's state. Exposed as a [ValueListenable] so the service is the only writer
  /// (enforced by the type system, not by review).
  ValueListenable<ConnectFlowStatus> get flow => _flow;

  /// `not_owner` when the last completed link could not auto-designate its originating list
  /// (FR-010); null otherwise.
  String? lastDesignationSkipped;

  /// True after a successful connect that left no voice list designated — the caller (a list
  /// drawer, or Settings) prompts for one.
  bool needsVoiceListPrompt = false;

  ConnectEntryPoint _entryPoint = ConnectEntryPoint.list;
  String? _originatingListId;
  String? _originatingListName;

  DateTime? _lastRefreshAt;

  // ── Status (the single source of truth) ────────────────────────────────────

  /// Seeds [status] from the last-known value persisted on the previous run, so a cold start
  /// renders the drawer's Alexa state immediately instead of blocking on the first network
  /// refresh. A no-op once [status] is already set.
  Future<void> hydrate() async {
    if (status.value != null) return;
    try {
      final VoiceLinkStatus? persisted = await _voiceStore.read();
      if (persisted != null && status.value == null) {
        status.value = persisted.copyWith(isStale: true);
      }
    } catch (_) {
      /* no cache, or unreadable — the background refresh is the fallback */
    }
  }

  /// Refreshes [status]. On a network failure the last-known value is retained and marked
  /// [VoiceLinkStatus.isStale]; it **never** flips to "not connected" (FR-028, spec 009 posture).
  Future<void> refresh() async {
    String idToken = '';
    try {
      idToken = await _idTokenOrEmpty();
      status.value = await _household.fetchVoiceLinkStatus(idToken);
      unawaited(_persistStatus());
      _retryAttempt = 0;
      _retry?.cancel();
    } catch (error, stack) {
      final bool connectivity = _isConnectivityError(error);
      // A 401 with no id token is just "not signed in" — an expected state, not a fault. A
      // connectivity failure is expected on a phone and never reported.
      final bool notSignedIn = idToken.isEmpty && error is HouseholdRequestException && error.statusCode == 401;
      if (!notSignedIn && !connectivity) _onError?.call(error, stack, 'alexa.refresh_status');
      final VoiceLinkStatus? previous = status.value;
      if (previous != null) {
        status.value = previous.copyWith(isStale: true);
      }
      if (connectivity) await _scheduleRetry();
    } finally {
      _lastRefreshAt = DateTime.now();
    }
  }

  // ── Background retry (spec 030, FR: slow or no connection fails gracefully) ──

  Timer? _retry;
  int _retryAttempt = 0;

  static const Duration _firstRetry = Duration(seconds: 5);
  static const Duration _maxRetry = Duration(minutes: 5);

  /// After a background refresh fails for lack of a connection, quietly try again: 5 s, then 10 s,
  /// doubling to a 5 minute ceiling, until one succeeds. Never shows a message. Only for someone
  /// who is signed in with a session token (a signed-out user has nothing to refresh), and only one
  /// retry is ever pending. A user-initiated check ([confirmLink]) is not retried: it shows the failure instead.
  Future<void> _scheduleRetry() async {
    if (_retry?.isActive ?? false) return;
    // Only someone signed in with an app session token. A legacy Google-only install is picked up
    // by the connectivity listener when the network returns (`AppServices`), and a signed-out
    // user has nothing to refresh.
    try {
      final String? token = await _store.readSessionToken();
      if (token == null || token.isEmpty) return;
    } catch (_) {
      return;
    }
    final int seconds = _firstRetry.inSeconds * (1 << _retryAttempt.clamp(0, 10));
    final Duration delay = Duration(seconds: seconds) > _maxRetry ? _maxRetry : Duration(seconds: seconds);
    _retryAttempt++;
    _retry = _retryTimerFactory(delay, () => unawaited(refresh()));
  }

  /// Whether this device has something to authenticate with: an app session token (any sign-in
  /// method) or a Google identity (an existing install that has not obtained a token yet).
  Future<bool> hasCredential() async {
    try {
      final String? token = await _store.readSessionToken();
      if (token != null && token.isNotEmpty) return true;
    } catch (_) {
      /* unreadable secure storage: fall through to Google */
    }
    return (await _idTokenOrEmpty()).isNotEmpty;
  }

  /// Refreshes only if the last refresh was more than [minInterval] ago — the app-foreground hook
  /// calls this so a plain foregrounding doesn't hit the network every time.
  Future<void> maybeRefresh({Duration minInterval = const Duration(seconds: 5)}) async {
    final DateTime? last = _lastRefreshAt;
    if (last != null && DateTime.now().difference(last) < minInterval) return;
    await refresh();
  }

  /// Resets [status] to a clean signed-out [VoiceLinkStatus] after the account has signed out.
  void markSignedOut() {
    status.value = VoiceLinkStatus(
      email: '',
      name: '',
      designatedHouseholdId: null,
      designatedListName: null,
      alexaLinked: false,
      signedIn: false,
    );
    unawaited(_persistStatus());
  }

  /// Signs this device out. The local half **always** completes — the server is told on a
  /// best-effort basis — because a restored/expired credential the server rejects must never trap a
  /// user in a signed-in state they can't leave. Returns [SignOutResult.serverNotNotified] when the
  /// server call was skipped or failed (so a requested Alexa disconnect has *not* happened).
  /// Rethrows only 409 (account still linked to Alexa on a bare sign-out) so the caller can offer
  /// "Disconnect Alexa & sign out" instead.
  Future<SignOutResult> signOut({required bool disconnectAlexa, required AnalyticsEntryPoint from}) async {
    String idToken = '';
    try {
      idToken = await _idTokenOrEmpty();
    } catch (_) {
      /* no usable Google identity — fall through to the session token / local-only path */
    }
    final bool hasCredential = idToken.isNotEmpty || (await _store.readSessionToken()) != null;

    SignOutResult result = SignOutResult.complete;
    if (hasCredential) {
      try {
        await _household.signOut(
            disconnectAlexa: disconnectAlexa, googleIdToken: idToken.isEmpty ? null : idToken);
        if (disconnectAlexa) await _analytics.disconnected(from);
      } catch (error, stack) {
        if (error is HouseholdRequestException && error.statusCode == 409) rethrow;
        final bool connectivity = error is SocketException || error is TimeoutException || error is HandshakeException;
        final bool rejected = error is HouseholdRequestException && (error.statusCode == 401 || error.statusCode == 403);
        if (!connectivity && !rejected) _onError?.call(error, stack, 'alexa.sign_out');
        result = SignOutResult.serverNotNotified;
      }
    } else if (disconnectAlexa) {
      result = SignOutResult.serverNotNotified;
    }

    try {
      await _googleSignIn?.signOut();
    } catch (error, stack) {
      _onError?.call(error, stack, 'alexa.google_sign_out');
    }
    // markSignedOut (not refresh): refresh() would hit /users/me with no credential and 401. Done
    // before touching secure storage so the UI never depends on it.
    markSignedOut();
    try {
      await _store.clearSessionToken();
    } catch (error, stack) {
      _onError?.call(error, stack, 'alexa.clear_session_token');
    }
    return result;
  }

  Future<void> _persistStatus() async {
    final VoiceLinkStatus? current = status.value;
    if (current == null) return;
    try {
      await _voiceStore.write(current);
    } catch (_) {
      /* best effort — the cache is an optimisation, not a source of truth */
    }
  }

  // ── Journey ───────────────────────────────────────────────────────────────

  /// Enters the guided connect journey from [entryPoint], resetting any previous outcome. The page
  /// then navigates to the connect flow page, whose check-connection button calls [confirmLink].
  void beginConnect({
    required ConnectEntryPoint entryPoint,
    String? originatingListId,
    String? originatingListName,
  }) {
    _entryPoint = entryPoint;
    _originatingListId = originatingListId;
    _originatingListName = originatingListName;
    _resetJourney();
    _setState(ConnectFlowState.idle);
  }

  /// The "check connection" action: signs in with Google (if needed), then polls
  /// `/link-status/poll` by that Google identity. On success stores the session token, applies
  /// the originating-list designation, and refreshes [status]. Never throws — a failure lands the
  /// flow in [ConnectFlowState.failed], which the page routes to the troubleshooting screen.
  /// Returns whether the link is now present.
  Future<bool> confirmLink() async {
    _resetJourney();
    _setState(ConnectFlowState.confirming);
    await _analytics.connectStarted(_analyticsEntryPoint);

    // Signed in by any method: check by account with the app session token. No Google sign-in.
    final String? sessionToken = await _store.readSessionToken();
    final bool byAccount = sessionToken != null && sessionToken.isNotEmpty;

    LinkStatusResult result;
    if (byAccount) {
      try {
        result = await _household.linkStatusByAccount(
          originatingListId: _originatingListId,
          originatingListName: _originatingListName,
        );
      } catch (error, stack) {
        if (!_isConnectivityError(error)) _onError?.call(error, stack, 'alexa.link_status');
        await _fail(ConnectFailureReason.network);
        return false;
      }
    } else {
      // No session token. With the sign-in service wired (the app), the page asks the user to sign
      // in first, so being here with no Google identity either means the sign-in did not happen:
      // never sign in with Google behind the user's back. An existing Google user who has not got a
      // token yet (they were offline) polls by Google identity as before. Without a sign-in
      // service (legacy wiring) the old in-app Google sign-in still applies.
      if (_auth != null && (await _idTokenOrEmpty()).isEmpty) {
        await _fail(ConnectFailureReason.signInFailed);
        return false;
      }
      if (!await _ensureSignedIn()) {
        await _fail(ConnectFailureReason.signInFailed);
        return false;
      }

      final String idToken = await _idTokenOrEmpty();
      if (idToken.isEmpty) {
        await _fail(ConnectFailureReason.signInFailed);
        return false;
      }

      try {
        result = await _household.linkStatus(
          googleIdToken: idToken,
          originatingListId: _originatingListId,
          originatingListName: _originatingListName,
        );
      } catch (error, stack) {
        if (!_isConnectivityError(error)) _onError?.call(error, stack, 'alexa.link_status');
        await _fail(ConnectFailureReason.network);
        return false;
      }
    }

    if (result.status == 'error') {
      // The poll got an HTTP error back. A 401 is the server refusing the sign-in (the session was
      // revoked, or the Google token expired): ask to sign in again. Anything else is the service
      // failing, which says nothing about whether Alexa is linked, so it must not look like
      // "not linked" — and it is a fault worth knowing about, so it is reported.
      final int? httpStatus = result.httpStatus;
      if (httpStatus == 401) {
        await _fail(ConnectFailureReason.signInFailed);
      } else {
        _onError?.call(
          HouseholdRequestException(statusCode: httpStatus ?? 0, body: ''),
          StackTrace.current,
          'alexa.link_status',
        );
        await _fail(ConnectFailureReason.server);
      }
      return false;
    }

    if (!result.isLinked) {
      final ConnectFailureReason reason =
          result.alexaPreviouslyLinked ? ConnectFailureReason.relinkInAlexa : ConnectFailureReason.notLinked;
      await _analytics.connectFailed(reason);
      _setState(ConnectFlowState.failed, reason: reason);
      return false;
    }

    await _completeLink(result);
    return true;
  }

  bool _rechecking = false;

  /// A check the user did not ask for, run while the help page waits for them to finish in the
  /// Alexa app (spec 031). It makes the same request as [confirmLink] but is invisible until it
  /// finds the link: it never changes [flow] on any other outcome, never prompts for sign-in, fires
  /// no analytics until it succeeds, and never runs alongside another check. Connectivity trouble
  /// is ignored (the caller simply tries again later); any other failure is reported. Returns
  /// whether the link was found (and the journey is now [ConnectFlowState.succeeded]).
  Future<bool> recheckQuietly() async {
    if (_rechecking || flow.value.state == ConnectFlowState.confirming) return false;
    _rechecking = true;
    try {
      final String? sessionToken = await _store.readSessionToken();
      final bool byAccount = sessionToken != null && sessionToken.isNotEmpty;
      final String idToken = byAccount ? '' : await _idTokenOrEmpty();
      if (!byAccount && idToken.isEmpty) return false;

      final LinkStatusResult result = byAccount
          ? await _household.linkStatusByAccount(
              originatingListId: _originatingListId,
              originatingListName: _originatingListName,
            )
          : await _household.linkStatus(
              googleIdToken: idToken,
              originatingListId: _originatingListId,
              originatingListName: _originatingListName,
            );

      if (result.status == 'error') {
        // A 401 is the sign-in being refused: the visible check already says so. Anything else is
        // the service failing, which is worth knowing about but not worth telling the user.
        if (result.httpStatus != 401) {
          _onError?.call(
            HouseholdRequestException(statusCode: result.httpStatus ?? 0, body: ''),
            StackTrace.current,
            'alexa.link_status',
          );
        }
        return false;
      }
      if (!result.isLinked) return false;

      await _completeLink(result);
      return true;
    } catch (error, stack) {
      if (!_isConnectivityError(error)) _onError?.call(error, stack, 'alexa.recheck');
      return false;
    } finally {
      _rechecking = false;
    }
  }

  /// Everything that follows a poll which found the link: store the session token, apply the
  /// originating-list designation, refresh [status] and land in [ConnectFlowState.succeeded].
  /// Shared by the user's "check connection" ([confirmLink]) and the help page's quiet re-check
  /// ([recheckQuietly]).
  Future<void> _completeLink(LinkStatusResult result) async {
    if (result.sessionToken != null && result.sessionToken!.isNotEmpty) {
      await _store.writeSessionToken(result.sessionToken!);
    }
    lastDesignationSkipped = result.designationSkipped;
    await _analytics.linkConfirmed();
    await refresh();
    await _applyLocalListDesignation(result);

    if (result.voiceListSet == 'auto') {
      await _analytics.voiceListSet(VoiceListMode.auto);
    }
    needsVoiceListPrompt =
        lastDesignationSkipped == null && status.value?.designatedHouseholdId == null;

    _setState(ConnectFlowState.succeeded);
    await _analytics.connectCompleted(_analyticsEntryPoint);
  }

  /// The user gave up. Terminal, idempotent, and a no-op once the journey already reached a
  /// terminal state (so it can never undo a success that landed while the page was closing).
  Future<void> abandonFlow() async {
    if (flow.value.isTerminal || flow.value.state == ConnectFlowState.idle) return;
    _setState(ConnectFlowState.failed);
    await _analytics.connectAbandoned();
  }

  /// The server answers `voiceListSet: "pending_local"` for a local-only originating list — it has
  /// no copy of that list's items/categories. The client completes designation through the normal
  /// seeding path, which uploads them and records the returned household id on the local list.
  Future<void> _applyLocalListDesignation(LinkStatusResult result) async {
    final String? listId = _originatingListId;
    if (result.voiceListSet != 'pending_local' || listId == null) return;
    try {
      await _designate(listId);
      await _analytics.voiceListSet(VoiceListMode.auto);
    } catch (e) {
      // Never fail the connect over this — the user is linked; they just pick a list next.
      debugPrint('[AlexaConnectionService] local-list designation failed: $e');
    }
  }

  // ── Voice-list designation (service-owned orchestration) ───────────────────

  /// id-token guard → repo call → refresh → analytics. Throws [AlexaNotSignedInException] when
  /// there is no identity at all; rethrows repo failures — the calling page shows the snackbar.
  Future<String> designateVoiceList(String listId, {required AnalyticsEntryPoint from}) async {
    final String householdId = await _designate(listId);
    await _analytics.voiceListChanged(from);
    return householdId;
  }

  Future<String> _designate(String listId) async {
    final String idToken = await _idTokenOrEmpty();
    // A user who connected has a session token but may never have called google_sign_in
    // interactively — the repo authenticates on the bearer, so only block when there is also no
    // stored session token.
    if (idToken.isEmpty && (await _store.readSessionToken()) == null) {
      throw const AlexaNotSignedInException();
    }
    final String householdId = await _household.designateVoiceList(idToken, listId);
    await refresh();
    return householdId;
  }

  Future<void> stopUsingVoiceList({required AnalyticsEntryPoint from}) async {
    final String idToken = await _idTokenOrEmpty();
    if (idToken.isEmpty && (await _store.readSessionToken()) == null) {
      throw const AlexaNotSignedInException();
    }
    await _household.unlinkVoiceList(idToken);
    await refresh();
    await _analytics.voiceListChanged(from);
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  Future<bool> _ensureSignedIn() async {
    if ((await _idTokenOrEmpty()).isNotEmpty) return true;
    if (_googleSignIn == null) return false;
    try {
      final account = await _googleSignIn.signIn();
      return account != null;
    } catch (error, stack) {
      _onError?.call(error, stack, 'alexa.google_sign_in');
      return false;
    }
  }

  Future<void> _fail(ConnectFailureReason reason) async {
    await _analytics.connectFailed(reason);
    _setState(ConnectFlowState.failed, reason: reason);
  }

  void _setState(ConnectFlowState state, {ConnectFailureReason? reason}) {
    _flow.value = ConnectFlowStatus(state, failureReason: reason);
  }

  void _resetJourney() {
    needsVoiceListPrompt = false;
    lastDesignationSkipped = null;
  }

  AnalyticsEntryPoint get _analyticsEntryPoint =>
      _entryPoint == ConnectEntryPoint.list ? AnalyticsEntryPoint.listDrawer : AnalyticsEntryPoint.settings;

  Future<String> _idTokenOrEmpty() async => (await _googleSignIn?.idToken()) ?? '';

  void dispose() {
    _retry?.cancel();
    status.dispose();
    _flow.dispose();
  }
}
