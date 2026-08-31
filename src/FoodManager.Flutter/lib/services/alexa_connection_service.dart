import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'analytics_service.dart';
import 'alexa_link_service.dart';
import 'google_sign_in_service.dart';
import 'household_repository.dart';
import 'session_token_store.dart';

/// Every state the connect journey can be in. Exhaustive and mutually exclusive: the service is
/// the **only** writer (constitution Principle II — pages bind, they never poke state), so a
/// transition can't be raced or skipped by a page, a lifecycle callback, or a deep link.
///
/// ```
///                    beginConnect
///                   ┌────────────┐
///                   ▼            │
///   ┌──────────► idle ───startConnect──► starting ──launch ok / launch failed──► awaitingReturn
///   │                                       │                                        │
///   │                                  attempt/store                         redirect │ resume-poll
///   │                                    failure                             identity-poll
///   │                                       ▼                                        ▼
///   │                                    failed ◄──terminal poll status────────  confirming
///   │                                       ▲                                    │  │  │
///   │                                       │                            pending │  │  └─► needsReconciliation
///   │                                       │                                    │  │            │
///   │                            resume window elapsed / abandonFlow             │ linked        │
///   │                                       ▼                                    │  ▼      adoptNew│relinkCurrent
///   └───────────── beginConnect ───── abandoned                     awaitingReturn  succeeded ◄────┘
/// ```
///
/// `idle` is what the intro screen renders; `starting`/`awaitingReturn`/`confirming` all render the
/// spinner; `succeeded`, `failed`, `abandoned` and `needsReconciliation` are the terminal states
/// `main.dart` surfaces.
enum ConnectFlowState {
  /// No journey, or a journey reset to its intro screen by [AlexaConnectionService.beginConnect].
  idle,

  /// Registering the attempt and launching Amazon's authorize URL.
  starting,

  /// Launched (or handed to the fallback wizard); waiting for the redirect OR a resume-poll.
  awaitingReturn,

  /// A `/link-status/poll` call is in flight. At most one ever is.
  confirming,

  /// Terminal: linked, session token stored, designation applied.
  succeeded,

  /// Terminal: the link completed as a different identity (FR-033) — the reconciliation card.
  needsReconciliation,

  /// Terminal: the attempt failed for [ConnectFlowStatus.failureReason].
  failed,

  /// Terminal: the user backed out, or the 1-hour resume window elapsed with no confirmation.
  abandoned,
}

/// An immutable snapshot of the connect journey. Value equality so the notifier does not wake
/// listeners for a no-op transition.
@immutable
class ConnectFlowStatus {
  const ConnectFlowStatus(this.state, {this.failureReason});

  final ConnectFlowState state;

  /// Set only when [state] is [ConnectFlowState.failed].
  final ConnectFailureReason? failureReason;

  /// The states `main.dart` must surface to the user even when the originating page is gone.
  bool get isTerminal =>
      state == ConnectFlowState.succeeded ||
      state == ConnectFlowState.needsReconciliation ||
      state == ConnectFlowState.failed ||
      state == ConnectFlowState.abandoned;

  /// True while a launch/confirmation is in progress — the pages' spinner.
  bool get isBusy =>
      state == ConnectFlowState.starting ||
      state == ConnectFlowState.awaitingReturn ||
      state == ConnectFlowState.confirming;

  @override
  bool operator ==(Object other) =>
      other is ConnectFlowStatus && other.state == state && other.failureReason == failureReason;

  @override
  int get hashCode => Object.hash(state, failureReason);

  @override
  String toString() => 'ConnectFlowStatus($state${failureReason == null ? '' : ', $failureReason'})';
}

/// Which trigger asked for a confirmation. All three funnel through one guarded path.
enum _ConfirmSource {
  /// The Android App Link came back with `code` + `state` — the fast path.
  redirect,

  /// The app was foregrounded with an attempt still pending — the SC-003 guarantee.
  resumePoll,

  /// The hidden fallback wizard's "I've enabled it" — polls by Google identity, no nonce.
  identityPoll,
}

/// What a confirmation attempt concluded.
enum _ConfirmOutcome {
  /// Linked and finalized — [AlexaConnectionService.status] is authoritative as of now.
  finalized,

  /// The server hasn't seen the link yet; the attempt is kept for the next resume.
  stillPending,

  /// A terminal answer that is not a success (failed / abandoned / reconciliation).
  terminal,

  /// Nothing to confirm: no attempt, a nonce that isn't ours, or a corrupt stored attempt.
  noAttempt,

  /// A transport failure — retry on the next resume.
  transient,
}

/// Thrown by [AlexaConnectionService.designateVoiceList] / [stopUsingVoiceList] when the device
/// has no Google identity — the calling page surfaces a "sign in first" message instead of
/// sending `''` as the id token and getting a confusing 401 (Workstream D/E).
class AlexaNotSignedInException implements Exception {
  const AlexaNotSignedInException();
  @override
  String toString() => 'AlexaNotSignedInException';
}

/// Turns a raw exception from an Alexa/`FoodManager.Api` call into a message a user can act on,
/// without exposing exception internals (socket errors, stack traces) in the UI. The original
/// error is always logged via [debugPrint] first — visible in `flutter run` / `adb logcat` — so
/// debugging doesn't require reproducing the failure with a debugger attached.
///
/// Lives here, beside [AlexaNotSignedInException], because it is that exception's counterpart:
/// three pages had drifted into three different renderings of the same failures (Settings knew
/// about timeouts and status codes; the two list pages collapsed everything into one message).
/// [where] only tags the log line.
String friendlyAlexaError(Object error, {String where = 'Alexa'}) {
  debugPrint('[$where] $error');
  if (error is AlexaNotSignedInException) {
    return 'Sign in with Google first to use Alexa.';
  }
  if (error is SocketException || error is HandshakeException) {
    return "Can't reach the Food Manager server. Check your connection and try again.";
  }
  if (error is TimeoutException) {
    return 'The Food Manager server took too long to respond. Try again.';
  }
  if (error is HouseholdRequestException) {
    if (error.statusCode == 401 || error.statusCode == 403) {
      return 'Your Google sign-in was not accepted by the server. Try signing in again.';
    }
    return 'The Food Manager server returned an error (${error.statusCode}). Try again later.';
  }
  return 'Something went wrong. Try again.';
}

/// The per-list drawer's Alexa state (FR-024, data-model.md). Exactly four, exhaustive and
/// mutually exclusive by construction — there is no fifth branch and no "unknown", which is what
/// makes SC-002 (zero contradictions across views) structural rather than a matter of careful
/// coding.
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

/// Pure, widget-free derivation of a list drawer's Alexa state (FR-024). A function purely of the
/// link status and which household is designated: [listHouseholdId] is the *list's* household GUID
/// (`list.householdId`) — a list that has never been shared has none and therefore can't be the
/// designated one. Owner-gating of the designate action is the caller's concern, not this state.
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
/// The journey itself is a [ConnectFlowState] machine with three structural guarantees that four
/// rounds of piecemeal patching failed to produce:
///
/// 1. **One writer.** No page (and no lifecycle callback) may assign [flow]; they call
///    [beginConnect], [startConnect], [abandonFlow], [resolveReconciliation].
/// 2. **One confirmation at a time.** The redirect, the foreground resume-poll and the fallback
///    wizard's identity-poll all call the private `_confirm`, which coalesces onto a single
///    in-flight future. A second trigger joins that future instead of issuing its own poll — which
///    is what used to double-write the session token, double-fire the funnel, and then show a
///    "didn't finish" screen over a successful connect when poll B hit the consumed nonce.
/// 3. **One finalize, one set of analytics, one attempt-clear.** `_finalize` is guarded per journey
///    *and* per nonce, so even a redelivered App Link cannot re-run it; the journey funnel events
///    fire at most once each; and the pending attempt is written once in [startConnect] and cleared
///    exactly once when a terminal state is reached.
class AlexaConnectionService {
  AlexaConnectionService({
    required HouseholdRepository householdRepository,
    required SessionTokenStore sessionTokenStore,
    required AnalyticsService analytics,
    GoogleSignInService? googleSignInService,
    AlexaLinkService? linkService,
    Duration resumeWindow = const Duration(hours: 1),
  })  : _household = householdRepository,
        _store = sessionTokenStore,
        _analytics = analytics,
        _googleSignIn = googleSignInService,
        _link = linkService ?? AlexaLinkService(),
        _resumeWindow = resumeWindow;

  final HouseholdRepository _household;
  final SessionTokenStore _store;
  final AnalyticsService _analytics;
  final GoogleSignInService? _googleSignIn;
  final AlexaLinkService _link;
  final Duration _resumeWindow;

  /// The one status every view derives from. Null until the first [refresh].
  final ValueNotifier<VoiceLinkStatus?> status = ValueNotifier<VoiceLinkStatus?>(null);

  final ValueNotifier<ConnectFlowStatus> _flow =
      ValueNotifier<ConnectFlowStatus>(const ConnectFlowStatus(ConnectFlowState.idle));

  /// The connect journey's state. Exposed as a [ValueListenable], not a `ValueNotifier`, so
  /// "the service is the only writer" is enforced by the type system rather than by review — the
  /// direct page writes this redesign replaced are now un-writable (constitution Principle II).
  /// Pages drive transitions through [beginConnect], [startConnect], [abandonFlow] and
  /// [resolveReconciliation].
  ValueListenable<ConnectFlowStatus> get flow => _flow;

  /// True while an `AlexaConnectFlowPage` is mounted and rendering [flow] itself. `main.dart`
  /// checks this before pushing a page of its own for a terminal state — after the OS kills the app
  /// mid-hop the original page is gone, so nothing else would surface the reconciliation card
  /// (SC-005) or the success/failure outcome.
  bool connectFlowVisible = false;

  /// `not_owner` when the last completed link could not auto-designate its originating list
  /// (FR-010); null otherwise.
  String? lastDesignationSkipped;

  /// Set when the completing identity differed from the initiating one (FR-033) — drives the
  /// reconciliation card (US5).
  bool lastIdentityChanged = false;
  String? lastPreviousGoogleSubject;

  /// True when the server hard-rejected token issuance for an identity mismatch (F012-3), as
  /// opposed to a soft mismatch where a session token for the completing identity *was* minted.
  /// The two are resolved differently by [resolveReconciliation]. Not derived from the peer's
  /// email any more — the 409 no longer discloses one.
  bool lastMismatchWasHardRejection = false;

  /// True after a successful connect that left no voice list designated — the caller (a list
  /// drawer, or Settings) prompts for one. Never set when designation was skipped because the user
  /// doesn't own the originating list (FR-010): re-prompting there would try the same forbidden
  /// designation again.
  bool needsVoiceListPrompt = false;

  bool get hasPendingAttempt => _pendingCache != null;
  PendingConnectAttempt? _pendingCache;

  // ── Journey bookkeeping ────────────────────────────────────────────────────

  /// Journey-funnel events already recorded for the current attempt. FR-040 wants one event per
  /// step per journey, not one per code path that happens to reach it.
  final Set<String> _firedJourneyEvents = <String>{};

  /// Nonces already finalized. Outlives a journey on purpose: Android can redeliver a verified App
  /// Link (relaunch from recents, a duplicate intent) long after the attempt was consumed, and that
  /// must not re-run `_finalize`. Bounded — only the recent few can plausibly be redelivered.
  final List<String> _finalizedNonces = <String>[];
  static const int _finalizedNonceMemory = 8;

  /// Set the moment a journey finalizes, so a nonce-less identity-poll can't finalize twice either.
  bool _journeyFinalized = false;

  /// The single in-flight confirmation, if any (guarantee 2).
  Future<_ConfirmOutcome>? _confirmInFlight;

  /// The context the current journey started with, restored from the persisted attempt on a
  /// cold resume so a reconciliation resolved after process death still relinks the right list as
  /// the right identity.
  ConnectEntryPoint _entryPoint = ConnectEntryPoint.list;
  String? _originatingListId;
  String? _originatingListName;

  /// The email the app was signed in as when the current attempt started, or null if anonymous.
  /// Compared locally against the completing identity so a server bug cannot skip reconciliation.
  String? _initiatingIdentity;

  /// True once the hidden fallback wizard has been entered for the current journey — carried onto
  /// the resulting `alexa_connect_completed` as `used_fallback`.
  bool _usedFallback = false;

  DateTime? _lastRefreshAt;

  // ── Status (the single source of truth) ────────────────────────────────────

  /// Refreshes [status]. On a network failure the last-known value is retained and marked
  /// [VoiceLinkStatus.isStale]; it **never** flips to "not connected" (FR-028, spec 009 posture).
  Future<void> refresh() async {
    try {
      final String idToken = await _idTokenOrEmpty();
      status.value = await _household.fetchVoiceLinkStatus(idToken);
    } catch (_) {
      final VoiceLinkStatus? previous = status.value;
      if (previous != null) {
        status.value = previous.copyWith(isStale: true);
      }
      // previous == null: a cold start with no network — leave null; the UI shows
      // "not connected · couldn't refresh" rather than a blocking error.
    } finally {
      _lastRefreshAt = DateTime.now();
    }
  }

  /// Refreshes only if the last refresh was more than [minInterval] ago. Used by the app-foreground
  /// hook so a plain foregrounding doesn't hit the network every time, and — combined with
  /// awaiting [onAppResumed] first — so a stale parallel refresh can't overwrite a just-finalized
  /// connect with the pre-link state.
  Future<void> maybeRefresh({Duration minInterval = const Duration(seconds: 5)}) async {
    final DateTime? last = _lastRefreshAt;
    if (last != null && DateTime.now().difference(last) < minInterval) return;
    await refresh();
  }

  /// Resets [status] to a clean signed-out [VoiceLinkStatus] after the account has signed out.
  /// Called instead of [refresh] on the sign-out path: `refresh()` would hit `/users/me` with an
  /// empty token, 401, rethrow, and the catch would keep the stale `alexaLinked: true` status
  /// marked stale — leaving every Alexa-aware view rendering the user as still connected (F3).
  void markSignedOut() {
    status.value = VoiceLinkStatus(
      email: '',
      name: '',
      designatedHouseholdId: null,
      designatedListName: null,
      alexaLinked: false,
      signedIn: false,
    );
  }

  // ── Journey entry points (the only public writers of [flow]) ───────────────

  /// Enters the guided connect journey from [entryPoint], resetting any previous outcome. The page
  /// then navigates to the connect flow page, whose Continue button calls [startConnect].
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

  /// Starts (or retries) the primary App-to-App connect flow, carrying the originating list (null
  /// when launched from Settings). Returns the launch outcome so the caller can enter the fallback
  /// wizard on a failure (FR-017) — this method never throws and never dead-ends.
  Future<LaunchOutcome> startConnect({
    required ConnectEntryPoint entryPoint,
    String? originatingListId,
    String? originatingListName,
  }) =>
      _startConnect(
        entryPoint: entryPoint,
        originatingListId: originatingListId,
        originatingListName: originatingListName,
      );

  Future<LaunchOutcome> _startConnect({
    required ConnectEntryPoint entryPoint,
    String? originatingListId,
    String? originatingListName,
    String? identityOverride,
    bool forceNoIdentityHint = false,
  }) async {
    _entryPoint = entryPoint;
    _originatingListId = originatingListId;
    _originatingListName = originatingListName;
    _resetJourney();
    _setState(ConnectFlowState.starting);
    await _analytics.connectStarted(_analyticsEntryPoint);

    final ConnectAttemptSecrets secrets;
    final String deviceId;
    try {
      secrets = _link.mintSecrets();
      deviceId = (await _household.read()).deviceId;
    } catch (_) {
      await _toTerminal(ConnectFlowState.failed,
          reason: ConnectFailureReason.network, stage: ConnectStageParam.started);
      return LaunchOutcome.launchFailed;
    }

    // `identityOverride` is the reconciliation relink path: restart as the account the user
    // *started* as, not as the one the mismatched link completed as. `forceNoIdentityHint` is the
    // hard-409 adopt path: re-authenticate as the completing account, whose identity the 409
    // deliberately withheld — so restart with no `login_hint` and no initiating identity at all
    // (binding one here would raise a fresh, spurious mismatch when that same account completes).
    final String? email = forceNoIdentityHint
        ? null
        : identityOverride ??
            (status.value?.signedIn == true ? status.value?.email : _googleSignIn?.currentAccount?.email);
    _initiatingIdentity = email;

    final PendingConnectAttempt pending = PendingConnectAttempt(
      nonce: secrets.nonce,
      codeVerifier: secrets.codeVerifier,
      entryPoint: entryPoint,
      startedAt: DateTime.now(),
      originatingListId: originatingListId,
      originatingListName: originatingListName,
      lastStage: ConnectStage.launched,
      // Persisted so identity-change reconciliation still works after the OS kills the app
      // during the Alexa hop — the in-memory _initiatingIdentity does not survive that (FR-033).
      initiatingGoogleSubject: email,
    );

    try {
      await _household.createConnectAttempt(
        nonce: secrets.nonce,
        codeChallenge: secrets.codeChallenge,
        deviceId: deviceId,
        originatingListId: originatingListId,
        originatingListName: originatingListName,
        initiatingGoogleSubject: email,
      );
    } catch (_) {
      await _toTerminal(ConnectFlowState.failed,
          reason: ConnectFailureReason.network, stage: ConnectStageParam.started);
      return LaunchOutcome.launchFailed;
    }

    try {
      // The one and only write of the pending attempt. Overwriting any previous one here is
      // deliberate — it replaces speculative clearing elsewhere, which used to race this write.
      await _store.writePendingAttempt(pending);
    } catch (_) {
      // A Keystore write failure would orphan the link (the server has the attempt, this device
      // can't resume-poll it) — abort cleanly instead.
      await _toTerminal(ConnectFlowState.failed,
          reason: ConnectFailureReason.network, stage: ConnectStageParam.launched);
      return LaunchOutcome.launchFailed;
    }
    _pendingCache = pending;

    final LaunchOutcome outcome =
        await _link.launchAuthorize(_link.buildAuthorizeUrl(secrets, loginHint: email));
    if (outcome == LaunchOutcome.launched) {
      await _analytics.a2aLaunched();
    } else {
      // Not a failure: the hidden fallback wizard takes over and confirms by identity, which is
      // still an awaited return (FR-017 — never a dead end).
      _usedFallback = true;
      await _analytics.fallbackShown(
        outcome == LaunchOutcome.noAlexaApp ? FallbackReason.noAlexaApp : FallbackReason.launchFailed,
      );
    }
    _setState(ConnectFlowState.awaitingReturn);
    return outcome;
  }

  /// The user gave up — backed out of the fallback wizard, or dismissed the flow before it
  /// resolved. Terminal, idempotent, and a no-op once the journey already reached a terminal state
  /// (so it can never undo a success that landed while the page was closing).
  Future<void> abandonFlow() async {
    if (flow.value.isTerminal || flow.value.state == ConnectFlowState.idle) return;
    await _toTerminal(ConnectFlowState.abandoned, pending: _pendingCache);
  }

  // ── The three confirmation triggers ────────────────────────────────────────

  /// Handles the incoming App Link `https://{api-domain}/alexa/linked?code=…&state=…`.
  ///
  /// Returns whether the service **took ownership of resolving status** — i.e. it confirmed the
  /// link and already refreshed [status]. Returning `false` (no `code`/`state`, no stored attempt,
  /// a nonce that isn't ours, a corrupt stored attempt, or any non-success outcome) tells the
  /// caller its own authoritative `refresh()` must still run. Conflating "the URI matched" with
  /// "I resolved it" is what used to leave an already-linked user stuck on "not connected ·
  /// couldn't refresh" for the whole session.
  Future<bool> handleIncomingLink(Uri uri) async {
    final String? code = uri.queryParameters['code'];
    final String? state = uri.queryParameters['state'];
    if (code == null || state == null) return false;
    // A redelivered link for a nonce we already finalized: nothing to do, and status is current.
    if (_finalizedNonces.contains(state)) return true;

    final _ConfirmOutcome outcome =
        await _confirm(source: _ConfirmSource.redirect, code: code, expectedNonce: state);
    return outcome == _ConfirmOutcome.finalized;
  }

  /// Call on `AppLifecycleState.resumed`. Polls `/link-status` by nonce while an attempt is
  /// pending, resolves a completed link, and abandons the attempt once the 1-hour window elapses
  /// (FR-013, SC-003). A no-op when no attempt is pending.
  ///
  /// Returns `true` when it resolved a completed link (and therefore already refreshed [status]);
  /// the caller must then NOT fire a second parallel [refresh], which could complete later and
  /// clobber the just-finalized state.
  Future<bool> onAppResumed() async {
    final _ConfirmOutcome outcome = await _confirm(source: _ConfirmSource.resumePoll);
    return outcome == _ConfirmOutcome.finalized;
  }

  /// The fallback wizard's "I've enabled it" check (research.md §6): poll `/link-status` **by
  /// identity** (the wizard has a Google identity but never had a nonce). The server's by-identity
  /// mode runs with `applyDesignation: false`, so a link made this way lands in `noListChosen` and
  /// the caller re-prompts for a voice list ([needsVoiceListPrompt]). Returns whether the link is
  /// now present.
  Future<bool> confirmViaIdentity({required ConnectEntryPoint entryPoint}) async {
    _entryPoint = entryPoint;
    _usedFallback = true;
    final _ConfirmOutcome outcome = await _confirm(source: _ConfirmSource.identityPoll);
    return outcome == _ConfirmOutcome.finalized;
  }

  // ── One guarded confirmation path ──────────────────────────────────────────

  /// Coalescing guard (guarantee 2). A caller arriving while a confirmation is already running
  /// awaits that same future and issues no poll of its own — so the redirect and the resume-poll
  /// racing each other produce exactly one `/link-status/poll` call and one finalize.
  ///
  /// A coalesced caller's own `code` is dropped, which is harmless: the server treats `code` only
  /// as a non-authoritative hint for labelling `via` (see `LinkStatusController.Poll`).
  Future<_ConfirmOutcome> _confirm({
    required _ConfirmSource source,
    String? code,
    String? expectedNonce,
  }) async {
    final Future<_ConfirmOutcome>? inFlight = _confirmInFlight;
    if (inFlight != null) return inFlight;

    final Future<_ConfirmOutcome> run = source == _ConfirmSource.identityPoll
        ? _runIdentityConfirm()
        : _runNonceConfirm(code: code, expectedNonce: expectedNonce);
    _confirmInFlight = run;
    try {
      return await run;
    } finally {
      _confirmInFlight = null;
    }
  }

  /// Never throws — every failure maps to an outcome, so a caller can't be left hanging and the
  /// coalesced awaiters all observe the same answer.
  Future<_ConfirmOutcome> _runNonceConfirm({String? code, String? expectedNonce}) async {
    PendingConnectAttempt? pending;
    try {
      pending = await _store.readPendingAttempt();
    } catch (_) {
      // A corrupt / old-schema stored value must not wedge every future resume, and must not be
      // mistaken for "I resolved this" — clear it and reset.
      await _clearPendingSafely();
      _setState(ConnectFlowState.idle);
      return _ConfirmOutcome.noAttempt;
    }
    _pendingCache = pending;
    if (pending == null) return _ConfirmOutcome.noAttempt;
    if (expectedNonce != null && pending.nonce != expectedNonce) return _ConfirmOutcome.noAttempt;
    if (_finalizedNonces.contains(pending.nonce)) return _ConfirmOutcome.finalized;

    // Restore the journey context from the persisted attempt: after process death this is the only
    // record of which list started the flow and as whom, and a reconciliation resolved now must
    // relink the right list as the right identity.
    _entryPoint = pending.entryPoint;
    _originatingListId ??= pending.originatingListId;
    _originatingListName ??= pending.originatingListName;
    _initiatingIdentity ??= pending.initiatingGoogleSubject;

    if (DateTime.now().difference(pending.startedAt) > _resumeWindow) {
      await _toTerminal(ConnectFlowState.abandoned, pending: pending);
      return _ConfirmOutcome.terminal;
    }

    _setState(ConnectFlowState.confirming);

    LinkStatusResult result;
    try {
      // The PKCE verifier is required on the resume-poll too (F1): the server rejects a
      // nonce-only call. Only this device holds the verifier, so SC-003 is unaffected.
      result = await _household.linkStatus(
        nonce: pending.nonce,
        code: code,
        codeVerifier: pending.codeVerifier,
      );
    } catch (_) {
      if (code != null) await _fireOnce('a2a_returned', () => _analytics.a2aReturned(A2aResult.error));
      _setState(ConnectFlowState.awaitingReturn); // transient — try again next resume
      return _ConfirmOutcome.transient;
    }

    if (result.isLinked) {
      if (code != null) await _fireOnce('a2a_returned', () => _analytics.a2aReturned(A2aResult.success));
      await _finalize(result, pending,
          code != null ? LinkConfirmedVia.redirect : LinkConfirmedVia.resumePoll);
      return _ConfirmOutcome.finalized;
    }

    if (result.status == 'pending') {
      // Amazon's token call may just be lagging — keep the attempt and wait.
      _setState(ConnectFlowState.awaitingReturn);
      return _ConfirmOutcome.stillPending;
    }

    if (code != null) await _fireOnce('a2a_returned', () => _analytics.a2aReturned(A2aResult.error));

    if (result.status == 'identity_mismatch') {
      await _raiseReconciliation(result, pending);
      return _ConfirmOutcome.terminal;
    }

    await _toTerminal(
      ConnectFlowState.failed,
      reason: result.status == 'invalid_grant'
          ? ConnectFailureReason.pkceMismatch
          : result.status == 'error'
              ? ConnectFailureReason.serverError
              : ConnectFailureReason.expiredNonce,
      stage: ConnectStageParam.confirming,
      pending: pending,
    );
    return _ConfirmOutcome.terminal;
  }

  Future<_ConfirmOutcome> _runIdentityConfirm() async {
    final String idToken = await _idTokenOrEmpty();
    if (idToken.isEmpty) return _ConfirmOutcome.noAttempt;

    LinkStatusResult result;
    try {
      result = await _household.linkStatus(googleIdToken: idToken);
    } catch (_) {
      return _ConfirmOutcome.transient;
    }
    if (!result.isLinked) {
      await _fireOnce('connect_failed',
          () => _analytics.connectFailed(ConnectStageParam.confirming, ConnectFailureReason.notLinked));
      return _ConfirmOutcome.stillPending;
    }

    // The by-identity path has no nonce; `_journeyFinalized` is what keeps it single-shot. The
    // pending attempt (if the primary launch left one) is cleared inside `_finalize`, or
    // `onAppResumed` would poll a never-bound nonce for an hour and then fire a false
    // `connect_abandoned` over an actually-connected user.
    await _finalize(result, _pendingCache, LinkConfirmedVia.identityPoll);
    return _journeyFinalizedSucceeded ? _ConfirmOutcome.finalized : _ConfirmOutcome.terminal;
  }

  bool get _journeyFinalizedSucceeded => flow.value.state == ConnectFlowState.succeeded;

  // ── Terminal transitions ───────────────────────────────────────────────────

  /// Finalizes a confirmed link. Runs **at most once per journey** and at most once per nonce
  /// (guarantee 3): a coalesced second caller, a redelivered App Link, or a fallback confirmation
  /// arriving after the redirect already landed all fall out here without touching anything.
  Future<void> _finalize(LinkStatusResult result, PendingConnectAttempt? pending, LinkConfirmedVia via) async {
    final String? nonce = pending?.nonce;
    if (_journeyFinalized || (nonce != null && _finalizedNonces.contains(nonce))) return;
    _journeyFinalized = true;
    if (nonce != null) _rememberFinalizedNonce(nonce);

    if (result.sessionToken != null && result.sessionToken!.isNotEmpty) {
      await _store.writeSessionToken(result.sessionToken!);
    }
    // A Keystore failure clearing the attempt must not throw out of _finalize after the session
    // token was written — that would skip the terminal state and the completion analytics.
    await _clearPendingSafely();

    lastDesignationSkipped = result.designationSkipped;
    lastIdentityChanged = result.identityChanged;
    lastPreviousGoogleSubject = result.previousGoogleSubject;

    await _fireOnce('link_confirmed', () => _analytics.linkConfirmed(via));
    await refresh();

    // Compared both ways (research.md §8): the server reports it, and the client also checks
    // locally so a server bug cannot silently skip reconciliation (FR-034, SC-005).
    final String? completingEmail = result.voiceLinkStatus?.email ?? status.value?.email;
    final String? initiating = pending?.initiatingGoogleSubject ?? _initiatingIdentity;
    // Compared case-insensitively to match the server's OrdinalIgnoreCase: a casing-only
    // difference must not raise a spurious reconciliation card. Both sides must be non-empty.
    final bool localMismatch = initiating != null &&
        completingEmail != null &&
        initiating.isNotEmpty &&
        completingEmail.isNotEmpty &&
        initiating.toLowerCase() != completingEmail.toLowerCase();

    if (result.identityChanged || localMismatch) {
      await _raiseReconciliation(result, pending);
      return;
    }

    await _applyDesignation(result, pending);

    needsVoiceListPrompt =
        lastDesignationSkipped == null && status.value?.designatedHouseholdId == null;

    _setState(ConnectFlowState.succeeded);
    await _fireOnce(
      'connect_completed',
      () => _analytics.connectCompleted(_analyticsEntryPoint, usedFallback: _usedFallback),
    );
  }

  /// PART 3: the server cannot seed a household for a **local-only** originating list — it has no
  /// copy of that list's Items or Categories. Rather than creating an empty household that the
  /// local list would never learn about (leaving Alexa writing into an invisible list), the server
  /// answers `voiceListSet: "pending_local"` and the client completes designation through the
  /// existing seeding path, which uploads the Items/Categories *and* records the returned household
  /// id on the local list.
  Future<void> _applyDesignation(LinkStatusResult result, PendingConnectAttempt? pending) async {
    final String? listId = pending?.originatingListId ?? _originatingListId;
    if (result.voiceListSet == 'pending_local' && listId != null) {
      try {
        await _designate(listId);
        await _fireOnce('voice_list_set', () => _analytics.voiceListSet(VoiceListMode.auto));
        return;
      } catch (e) {
        // Never fail the connect over this — the user is linked; they just pick a list next.
        debugPrint('[AlexaConnectionService] local-list designation failed: $e');
        return;
      }
    }
    if (result.voiceListSet == 'auto') {
      await _fireOnce('voice_list_set', () => _analytics.voiceListSet(VoiceListMode.auto));
    }
  }

  Future<void> _raiseReconciliation(LinkStatusResult result, PendingConnectAttempt? pending) async {
    await _clearPendingSafely();
    lastIdentityChanged = true;
    lastPreviousGoogleSubject =
        result.previousGoogleSubject ?? pending?.initiatingGoogleSubject ?? _initiatingIdentity;
    lastMismatchWasHardRejection = result.status == 'identity_mismatch';
    _setState(ConnectFlowState.needsReconciliation);
    await _fireOnce('reconciliation_shown', () => _analytics.reconciliationShown());
  }

  /// The one place a journey ends in anything but success: clears the pending attempt exactly once
  /// and emits the matching terminal event at most once. A no-op if the journey already ended.
  Future<void> _toTerminal(
    ConnectFlowState state, {
    ConnectFailureReason? reason,
    ConnectStageParam stage = ConnectStageParam.confirming,
    PendingConnectAttempt? pending,
  }) async {
    if (flow.value.isTerminal) return;
    await _clearPendingSafely();
    _setState(state, reason: reason);
    switch (state) {
      case ConnectFlowState.failed:
        await _fireOnce('connect_failed',
            () => _analytics.connectFailed(stage, reason ?? ConnectFailureReason.serverError));
      case ConnectFlowState.abandoned:
        await _fireOnce('connect_abandoned',
            () => _analytics.connectAbandoned(_stageParam(pending?.lastStage ?? ConnectStage.started)));
      default:
        break;
    }
  }

  /// Resolves the reconciliation card (US5).
  ///
  /// [ReconciliationChoice.adoptNew] diverges by mismatch shape:
  ///  - **soft mismatch** — a session token was minted for the completing identity and is already
  ///    stored; it is simply kept and the journey completes as `succeeded`.
  ///  - **hard `409 identity_mismatch`** — the server minted no token and never ran a refresh as the
  ///    completing account, so there is nothing to "keep": declaring success here would show
  ///    "Connected" on this page while every other Alexa view stays "not connected" (SC-002), and
  ///    the user's choice would silently do nothing. Instead the stale token (if any, held for the
  ///    *initiating* identity) is discarded and the connect flow is restarted — carrying the same
  ///    entry point and originating list — so the user genuinely re-authenticates as the completing
  ///    account. The 409 withholds that account's identity, so the restart carries no `login_hint`.
  ///
  /// [ReconciliationChoice.relinkCurrent] discards the returned identity's session and restarts the
  /// flow with `login_hint` = the identity the user *started* as.
  Future<void> resolveReconciliation(ReconciliationChoice choice) async {
    await _analytics.reconciliationResolved(choice);
    final bool hardRejected = lastMismatchWasHardRejection;
    final String? previousIdentity = lastPreviousGoogleSubject;
    lastIdentityChanged = false;
    lastMismatchWasHardRejection = false;

    if (choice == ReconciliationChoice.adoptNew) {
      if (hardRejected) {
        // No token was minted for the completing account; the stored one (if any) belongs to the
        // identity the user is walking away from. Re-run the connect flow so they actually
        // re-authenticate as the completing account — declaring success here would leave the
        // connect page alone in claiming "Connected" (SC-002).
        await _store.clearSessionToken();
        status.value = null;
        await _startConnect(
          entryPoint: _entryPoint,
          originatingListId: _originatingListId,
          originatingListName: _originatingListName,
          forceNoIdentityHint: true,
        );
        return;
      }
      await refresh();
      needsVoiceListPrompt =
          lastDesignationSkipped == null && status.value?.designatedHouseholdId == null;
      _setState(ConnectFlowState.succeeded);
      await _fireOnce(
        'connect_completed',
        () => _analytics.connectCompleted(_analyticsEntryPoint, usedFallback: _usedFallback),
      );
      return;
    }

    await _store.clearSessionToken();
    status.value = null;
    await _startConnect(
      entryPoint: _entryPoint,
      originatingListId: _originatingListId,
      originatingListName: _originatingListName,
      identityOverride: previousIdentity,
    );
  }

  // ── Voice-list designation (service-owned orchestration, Workstream E) ─────

  /// Owns the designate-this-list orchestration that was triplicated across the list pages and
  /// Settings: id-token guard → repo call → refresh → analytics. Throws
  /// [AlexaNotSignedInException] when there is no identity at all, and rethrows repo failures — the
  /// calling page shows the snackbar. Returns the (possibly newly created) household id.
  Future<String> designateVoiceList(String listId, {required AnalyticsEntryPoint from}) async {
    final String householdId = await _designate(listId);
    await _analytics.voiceListChanged(from);
    return householdId;
  }

  Future<String> _designate(String listId) async {
    final String idToken = await _idTokenOrEmpty();
    // A user who connected via the primary A2A redirect flow has a session token but never signed
    // into google_sign_in — the repo authenticates that call on the bearer, so only block when
    // there is also no stored session token (F1).
    if (idToken.isEmpty && (await _store.readSessionToken()) == null) {
      throw const AlexaNotSignedInException();
    }
    final String householdId = await _household.designateVoiceList(idToken, listId);
    await refresh();
    return householdId;
  }

  /// Owns the stop-using-a-voice-list orchestration. Same contract as [designateVoiceList].
  Future<void> stopUsingVoiceList({required AnalyticsEntryPoint from}) async {
    final String idToken = await _idTokenOrEmpty();
    if (idToken.isEmpty && (await _store.readSessionToken()) == null) {
      throw const AlexaNotSignedInException();
    }
    await _household.unlinkVoiceList(idToken);
    await refresh();
    await _analytics.voiceListChanged(from);
  }

  // ── Fallback wizard helpers ────────────────────────────────────────────────

  /// Deep-links to the public skill-store listing from the fallback wizard (research.md §6).
  Future<LaunchOutcome> launchSkillStore() => _link.launchSkillStore();

  /// Signs in with Google inside the fallback wizard (the only place in-app sign-in remains
  /// user-visible) so the app has an identity to poll by (research.md §6).
  Future<bool> fallbackSignIn() async {
    if (_googleSignIn == null) return false;
    final account = await _googleSignIn.signIn();
    if (account == null) return false;
    await _analytics.fallbackSigninDone();
    return true;
  }

  // ── Internals ──────────────────────────────────────────────────────────────

  void _setState(ConnectFlowState state, {ConnectFailureReason? reason}) {
    _flow.value = ConnectFlowStatus(state, failureReason: reason);
  }

  void _resetJourney() {
    _firedJourneyEvents.clear();
    _journeyFinalized = false;
    _usedFallback = false;
    needsVoiceListPrompt = false;
    lastMismatchWasHardRejection = false;
    lastIdentityChanged = false;
    lastDesignationSkipped = null;
  }

  void _rememberFinalizedNonce(String nonce) {
    _finalizedNonces.add(nonce);
    if (_finalizedNonces.length > _finalizedNonceMemory) _finalizedNonces.removeAt(0);
  }

  /// Records a journey-funnel event at most once per journey (FR-040).
  Future<void> _fireOnce(String key, Future<void> Function() emit) async {
    if (!_firedJourneyEvents.add(key)) return;
    await emit();
  }

  Future<void> _clearPendingSafely() async {
    try {
      await _store.clearPendingAttempt();
    } catch (_) {
      /* best effort */
    }
    _pendingCache = null;
  }

  AnalyticsEntryPoint get _analyticsEntryPoint =>
      _entryPoint == ConnectEntryPoint.list ? AnalyticsEntryPoint.listDrawer : AnalyticsEntryPoint.settings;

  ConnectStageParam _stageParam(ConnectStage stage) => switch (stage) {
        ConnectStage.started => ConnectStageParam.started,
        ConnectStage.intro => ConnectStageParam.intro,
        ConnectStage.launched => ConnectStageParam.launched,
        ConnectStage.returned => ConnectStageParam.returned,
        ConnectStage.confirming => ConnectStageParam.confirming,
        ConnectStage.designating => ConnectStageParam.designating,
      };

  Future<String> _idTokenOrEmpty() async => (await _googleSignIn?.idToken()) ?? '';

  void dispose() {
    status.dispose();
    _flow.dispose();
  }
}
