import 'dart:async';

import 'package:flutter/foundation.dart';

import 'analytics_service.dart';
import 'alexa_link_service.dart';
import 'google_sign_in_service.dart';
import 'household_repository.dart';
import 'session_token_store.dart';

/// Where the connect journey is right now, for the connect-flow pages to render (they bind only).
enum ConnectFlowPhase { idle, intro, inProgress, success, didntFinish, reconciliation }

/// Thrown by [AlexaConnectionService.designateVoiceList] / [stopUsingVoiceList] when the device
/// has no Google identity — the calling page surfaces a "sign in first" message instead of
/// sending `''` as the id token and getting a confusing 401 (Workstream D/E).
class AlexaNotSignedInException implements Exception {
  const AlexaNotSignedInException();
  @override
  String toString() => 'AlexaNotSignedInException';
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

/// The single source of truth for Alexa connection state (research.md §7). Every view that shows
/// Alexa state — each list drawer, `shopping_list_page`, `lists_home_page`, `settings_page` —
/// listens to [status] rather than fetching independently, so two screens can never render
/// different answers (SC-002). Also owns the connect journey: launching Amazon's App-to-App flow,
/// the foreground resume-poll with a 1-hour window, and designation-on-success.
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

  final ValueNotifier<ConnectFlowPhase> flowPhase = ValueNotifier<ConnectFlowPhase>(ConnectFlowPhase.idle);

  /// True while an [AlexaConnectFlowPage] is mounted and observing [flowPhase] itself. `main.dart`
  /// checks this before routing a terminal/reconciliation phase to a freshly pushed connect page —
  /// after the OS kills the app mid-hop the original page is gone, so nothing else would surface
  /// the reconciliation card (SC-005) or the success/failure outcome.
  bool connectFlowVisible = false;

  /// `not_owner` when the last completed link could not auto-designate its originating list
  /// (FR-010); null otherwise.
  String? lastDesignationSkipped;

  /// Set when the completing identity differed from the initiating one (FR-033) — drives the
  /// reconciliation card (US5).
  bool lastIdentityChanged = false;
  String? lastPreviousGoogleSubject;

  /// The identity the link actually completed as, when the server hard-rejected token issuance for
  /// an identity mismatch (F012-3). Non-null ⇒ there is no session token for that account, so
  /// [ReconciliationChoice.adoptNew] must re-run the connect flow rather than adopt a stored token.
  String? lastCompletingEmail;

  void _raiseReconciliationFromMismatch(LinkStatusResult result, PendingConnectAttempt? pending) {
    lastIdentityChanged = true;
    lastPreviousGoogleSubject =
        result.previousGoogleSubject ?? pending?.initiatingGoogleSubject ?? _initiatingEmail;
    lastCompletingEmail = result.completingEmail;
    flowPhase.value = ConnectFlowPhase.reconciliation;
    unawaited(_analytics.reconciliationShown());
  }

  /// The email the app was signed in as when the current attempt started, or null if anonymous.
  /// Compared locally against the completing identity so a server bug cannot skip reconciliation.
  String? _initiatingEmail;
  ConnectEntryPoint _lastEntryPoint = ConnectEntryPoint.list;
  String? _lastOriginatingListId;
  String? _lastOriginatingListName;

  bool get hasPendingAttempt => _pendingCache != null;
  PendingConnectAttempt? _pendingCache;

  /// True once the hidden fallback wizard has been entered for the current journey — carried onto
  /// the resulting `alexa_connect_completed` as `used_fallback` (FR — analytics).
  bool _usedFallback = false;

  DateTime? _lastRefreshAt;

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
  /// connect with the pre-link state (Workstream C race).
  Future<void> maybeRefresh({Duration minInterval = const Duration(seconds: 5)}) async {
    final DateTime? last = _lastRefreshAt;
    if (last != null && DateTime.now().difference(last) < minInterval) return;
    await refresh();
  }

  /// Starts the primary App-to-App connect flow from [entryPoint], carrying the originating list
  /// (null when launched from Settings). Returns the launch outcome so the caller can enter the
  /// fallback wizard on a failure (FR-017) — this method never dead-ends.
  Future<LaunchOutcome> startConnect({
    required ConnectEntryPoint entryPoint,
    String? originatingListId,
    String? originatingListName,
  }) async {
    _usedFallback = false;
    flowPhase.value = ConnectFlowPhase.inProgress;
    await _analytics.connectStarted(
      entryPoint == ConnectEntryPoint.list ? AnalyticsEntryPoint.listDrawer : AnalyticsEntryPoint.settings,
    );

    final ConnectAttemptSecrets secrets = _link.mintSecrets();
    final String deviceId = (await _household.read()).deviceId;
    final String? email = status.value?.signedIn == true ? status.value?.email : _googleSignIn?.currentAccount?.email;
    _initiatingEmail = email;
    _lastEntryPoint = entryPoint;
    _lastOriginatingListId = originatingListId;
    _lastOriginatingListName = originatingListName;

    final PendingConnectAttempt pending = PendingConnectAttempt(
      nonce: secrets.nonce,
      codeVerifier: secrets.codeVerifier,
      entryPoint: entryPoint,
      startedAt: DateTime.now(),
      originatingListId: originatingListId,
      originatingListName: originatingListName,
      lastStage: ConnectStage.started,
      // Persisted so identity-change reconciliation still works after the OS kills the app
      // during the Alexa hop — the in-memory _initiatingEmail does not survive that (F3, FR-033).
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
      flowPhase.value = ConnectFlowPhase.didntFinish;
      await _analytics.connectFailed(ConnectStageParam.started, ConnectFailureReason.network);
      return LaunchOutcome.launchFailed;
    }

    try {
      await _store.writePendingAttempt(pending.copyWith(lastStage: ConnectStage.launched));
    } catch (_) {
      // A Keystore write failure here would orphan the link (server has the attempt, this device
      // can't resume-poll it) — abort cleanly instead (F).
      flowPhase.value = ConnectFlowPhase.didntFinish;
      await _analytics.connectFailed(ConnectStageParam.launched, ConnectFailureReason.network);
      return LaunchOutcome.launchFailed;
    }
    _pendingCache = pending;

    final Uri url = _link.buildAuthorizeUrl(secrets, loginHint: email);
    final LaunchOutcome outcome = await _link.launchAuthorize(url);
    if (outcome == LaunchOutcome.launched) {
      await _analytics.a2aLaunched();
    } else {
      _usedFallback = true;
      await _analytics.fallbackShown(
        outcome == LaunchOutcome.noAlexaApp ? FallbackReason.noAlexaApp : FallbackReason.launchFailed,
      );
    }
    return outcome;
  }

  /// Call on `AppLifecycleState.resumed`. Polls `/link-status` by nonce while an attempt is
  /// pending, resolves a completed link, and abandons the attempt once the 1-hour window elapses
  /// (FR-013, SC-003). A no-op when no attempt is pending.
  ///
  /// Returns `true` when it resolved a completed link (and therefore already refreshed [status] via
  /// [_finalize]); the caller must then NOT fire a second parallel [refresh], which could complete
  /// later and clobber the just-finalized state (Workstream C).
  Future<bool> onAppResumed() async {
    PendingConnectAttempt? pending;
    try {
      pending = await _store.readPendingAttempt();
    } catch (_) {
      // A corrupt / old-schema stored value must not wedge every future resume (Workstream F).
      await _clearPendingSafely();
      flowPhase.value = ConnectFlowPhase.idle;
      return false;
    }
    _pendingCache = pending;
    if (pending == null) return false;

    if (DateTime.now().difference(pending.startedAt) > _resumeWindow) {
      await _clearPendingSafely();
      flowPhase.value = ConnectFlowPhase.didntFinish;
      await _analytics.connectAbandoned(_stageParam(pending.lastStage));
      return false;
    }

    LinkStatusResult result;
    try {
      // The PKCE verifier is required on the resume-poll too (F1): the server rejects a
      // nonce-only call. Only this device holds the verifier, so SC-003 is unaffected.
      result = await _household.linkStatus(nonce: pending.nonce, codeVerifier: pending.codeVerifier);
    } catch (_) {
      return false; // transient — try again next resume
    }

    if (result.isLinked) {
      await _finalize(result, pending, LinkConfirmedVia.resumePoll);
      return true;
    } else if (result.status == 'identity_mismatch') {
      await _clearPendingSafely();
      _raiseReconciliationFromMismatch(result, pending);
      return false;
    } else if (result.status == 'expired' || result.status == 'unknown') {
      await _clearPendingSafely();
      flowPhase.value = ConnectFlowPhase.didntFinish;
      await _analytics.connectFailed(ConnectStageParam.confirming, ConnectFailureReason.expiredNonce);
    } else if (result.status == 'invalid_grant' || result.status == 'error') {
      // A corrupted stored verifier / mapped error must not re-fail every foreground for an hour —
      // clear and route to didn't-finish, mirroring handleIncomingLink (F5).
      await _clearPendingSafely();
      flowPhase.value = ConnectFlowPhase.didntFinish;
      await _analytics.connectFailed(ConnectStageParam.confirming, ConnectFailureReason.pkceMismatch);
    }
    // 'pending' — keep waiting for the next resume
    return false;
  }

  Future<void> _clearPendingSafely() async {
    try {
      await _store.clearPendingAttempt();
    } catch (_) {
      /* best effort */
    }
    _pendingCache = null;
  }

  /// Handles the incoming App Link `https://{api-domain}/alexa/linked?code=…&state=…` — exchanges
  /// via `/link-status` and updates the notifier (FR — redirect path).
  Future<void> handleIncomingLink(Uri uri) async {
    final String? code = uri.queryParameters['code'];
    final String? state = uri.queryParameters['state'];
    if (code == null || state == null) return;

    PendingConnectAttempt? pending;
    try {
      pending = await _store.readPendingAttempt();
    } catch (_) {
      // Corrupt / old-schema stored value — clear it and reset rather than throwing on every
      // redirect (F).
      await _clearPendingSafely();
      flowPhase.value = ConnectFlowPhase.idle;
      return;
    }
    if (pending == null || pending.nonce != state) return;

    LinkStatusResult result;
    try {
      result = await _household.linkStatus(nonce: state, code: code, codeVerifier: pending.codeVerifier);
    } catch (_) {
      await _analytics.a2aReturned(A2aResult.error);
      return;
    }
    if (result.isLinked) {
      await _analytics.a2aReturned(A2aResult.success);
      await _finalize(result, pending, LinkConfirmedVia.redirect);
      return;
    }
    await _analytics.a2aReturned(A2aResult.error);
    if (result.status == 'identity_mismatch') {
      await _clearPendingSafely();
      _raiseReconciliationFromMismatch(result, pending);
      return;
    }
    if (result.status == 'pending') return; // Amazon's token call may just be lagging — keep polling
    // invalid_grant / expired / unknown / any other terminal failure: clear the attempt and route
    // to didn't-finish (Retry/Help) rather than leaving flowPhase stuck at inProgress forever (F).
    await _clearPendingSafely();
    flowPhase.value = ConnectFlowPhase.didntFinish;
    await _analytics.connectFailed(
      ConnectStageParam.confirming,
      result.status == 'invalid_grant' ? ConnectFailureReason.pkceMismatch : ConnectFailureReason.expiredNonce,
    );
  }

  Future<void> _finalize(LinkStatusResult result, PendingConnectAttempt pending, LinkConfirmedVia via) async {
    if (result.sessionToken != null && result.sessionToken!.isNotEmpty) {
      await _store.writeSessionToken(result.sessionToken!);
    }
    // A Keystore failure clearing the attempt must not throw out of _finalize after the session
    // token was written — that would skip the success phase + connectCompleted analytics (F7).
    await _clearPendingSafely();

    lastDesignationSkipped = result.designationSkipped;
    lastIdentityChanged = result.identityChanged;
    lastPreviousGoogleSubject = result.previousGoogleSubject;

    await _analytics.linkConfirmed(via);
    if (result.voiceListSet == 'auto') {
      await _analytics.voiceListSet(VoiceListMode.auto);
    }

    await refresh();

    final AnalyticsEntryPoint entryPoint =
        pending.entryPoint == ConnectEntryPoint.list ? AnalyticsEntryPoint.listDrawer : AnalyticsEntryPoint.settings;

    // Compared both ways (research.md §8): the server reports it, and the client also checks
    // locally so a server bug cannot silently skip reconciliation (FR-034, SC-005).
    final String? completingEmail = result.voiceLinkStatus?.email ?? status.value?.email;
    // Read the initiating identity from the persisted attempt, not just in-memory _initiatingEmail,
    // so a cold-resume after process death still reconciles (F3).
    final String? initiatingIdentity = pending.initiatingGoogleSubject ?? _initiatingEmail;
    // Compare case-insensitively to match the server's OrdinalIgnoreCase (F): a casing-only
    // difference must not raise a spurious reconciliation card. Both sides must be non-empty.
    final bool localMismatch = initiatingIdentity != null &&
        completingEmail != null &&
        initiatingIdentity.isNotEmpty &&
        completingEmail.isNotEmpty &&
        initiatingIdentity.toLowerCase() != completingEmail.toLowerCase();

    if (result.identityChanged || localMismatch) {
      lastIdentityChanged = true;
      lastPreviousGoogleSubject =
          result.previousGoogleSubject ?? pending.initiatingGoogleSubject ?? _initiatingEmail;
      flowPhase.value = ConnectFlowPhase.reconciliation;
      await _analytics.reconciliationShown();
      return;
    }

    flowPhase.value = ConnectFlowPhase.success;
    await _analytics.connectCompleted(entryPoint, usedFallback: _usedFallback);
  }

  /// Resolves the reconciliation card (US5). [ReconciliationChoice.adoptNew] keeps the session
  /// token minted for the returned identity (already stored) and completes; [relinkCurrent]
  /// discards it and restarts the flow with `login_hint` = the original identity, retaining no
  /// link for this device.
  Future<void> resolveReconciliation(ReconciliationChoice choice) async {
    await _analytics.reconciliationResolved(choice);
    lastIdentityChanged = false;

    // The server hard-rejected token issuance (F012-3) — there is no stored session to adopt, so
    // even adoptNew must re-run the connect flow (the user picks the account in Amazon/Google's UI).
    final bool noStoredSession = lastCompletingEmail != null;
    lastCompletingEmail = null;

    if (choice == ReconciliationChoice.adoptNew && !noStoredSession) {
      await refresh();
      flowPhase.value = ConnectFlowPhase.success;
      await _analytics.connectCompleted(
        _lastEntryPoint == ConnectEntryPoint.list ? AnalyticsEntryPoint.listDrawer : AnalyticsEntryPoint.settings,
        usedFallback: _usedFallback,
      );
      return;
    }

    // relinkCurrent: discard the returned identity's token and start over as the original account.
    await _store.clearSessionToken();
    status.value = null;
    await startConnect(
      entryPoint: _lastEntryPoint,
      originatingListId: _lastOriginatingListId,
      originatingListName: _lastOriginatingListName,
    );
  }

  /// True after [confirmViaIdentity] linked but left no voice list designated — the caller (a
  /// list-drawer fallback) should prompt for one, since by-identity mode never auto-designates
  /// (F-LOW3). Cleared on the next [beginConnect]/[refresh]-driven designation.
  bool needsVoiceListPrompt = false;

  /// The fallback wizard's "I've enabled it" check (research.md §6): poll `/link-status` **by
  /// identity** (the wizard has a Google identity but never had a nonce). Unlike the primary flow,
  /// the server's by-identity mode runs with `applyDesignation: false` and no originating list, so
  /// **no auto-designation happens** (F-LOW3) — a link made this way lands in `noListChosen`. The
  /// caller re-prompts for a voice list ([needsVoiceListPrompt]); Settings already does this via
  /// `_connectFromSettings`. Returns whether the link is now present.
  Future<bool> confirmViaIdentity({required ConnectEntryPoint entryPoint}) async {
    final String idToken = await _idTokenOrEmpty();
    if (idToken.isEmpty) return false;

    LinkStatusResult result;
    try {
      result = await _household.linkStatus(googleIdToken: idToken);
    } catch (_) {
      return false;
    }
    if (!result.isLinked) {
      await _analytics.connectFailed(ConnectStageParam.confirming, ConnectFailureReason.notLinked);
      return false;
    }

    if (result.sessionToken != null && result.sessionToken!.isNotEmpty) {
      await _store.writeSessionToken(result.sessionToken!);
    }
    // The primary A2A launch may have failed and left a PendingConnectAttempt; linking via the
    // fallback wizard here must clear it, or onAppResumed polls a never-bound nonce forever and
    // eventually fires a false connectAbandoned over an actually-connected user (F4).
    await _clearPendingSafely();
    lastDesignationSkipped = result.designationSkipped;
    lastIdentityChanged = result.identityChanged;
    lastPreviousGoogleSubject = result.previousGoogleSubject;
    _usedFallback = true;

    await _analytics.linkConfirmed(LinkConfirmedVia.identityPoll);
    if (result.voiceListSet == 'auto') {
      await _analytics.voiceListSet(VoiceListMode.auto);
    }
    await refresh();

    // A completing identity different from the one that started the fallback still routes to
    // reconciliation, never a silent switch (F, FR-033/034) — mirrors _finalize.
    if (result.identityChanged) {
      lastIdentityChanged = true;
      lastPreviousGoogleSubject = result.previousGoogleSubject ?? _initiatingEmail;
      flowPhase.value = ConnectFlowPhase.reconciliation;
      await _analytics.reconciliationShown();
      return true;
    }

    needsVoiceListPrompt = status.value?.designatedHouseholdId == null;

    flowPhase.value = ConnectFlowPhase.success;
    await _analytics.connectCompleted(
      entryPoint == ConnectEntryPoint.list ? AnalyticsEntryPoint.listDrawer : AnalyticsEntryPoint.settings,
      usedFallback: true,
    );
    return true;
  }

  /// Enters the guided connect journey from [entryPoint] (constitution II: pages bind only and no
  /// longer poke `flowPhase.value` directly — Workstream E). The page then navigates to
  /// [AlexaConnectFlowPage]; its Continue button calls [startConnect].
  void beginConnect({
    required ConnectEntryPoint entryPoint,
    String? originatingListId,
    String? originatingListName,
  }) {
    _lastEntryPoint = entryPoint;
    _lastOriginatingListId = originatingListId;
    _lastOriginatingListName = originatingListName;
    needsVoiceListPrompt = false;
    lastCompletingEmail = null;
    // Defensive: a stale attempt from a prior abandoned run must not linger into a fresh journey (F4).
    unawaited(_clearPendingSafely());
    flowPhase.value = ConnectFlowPhase.intro;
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

  /// Owns the designate-this-list orchestration that was triplicated across the list pages and
  /// Settings (Workstream E): id-token guard → repo call → refresh → analytics. Throws
  /// [AlexaNotSignedInException] when there is no Google identity, and rethrows repo failures — the
  /// calling page shows the snackbar. Returns the (possibly newly created) household id.
  Future<String> designateVoiceList(String listId, {required AnalyticsEntryPoint from}) async {
    final String idToken = await _idTokenOrEmpty();
    // A user who connected via the primary A2A redirect flow has a session token but never signed
    // into google_sign_in — the repo authenticates that call on the bearer, so only block when
    // there is also no stored session token (F1).
    if (idToken.isEmpty && (await _store.readSessionToken()) == null) {
      throw const AlexaNotSignedInException();
    }
    final String householdId = await _household.designateVoiceList(idToken, listId);
    await refresh();
    await _analytics.voiceListChanged(from);
    return householdId;
  }

  /// Owns the stop-using-a-voice-list orchestration (Workstream E). Same contract as
  /// [designateVoiceList].
  Future<void> stopUsingVoiceList({required AnalyticsEntryPoint from}) async {
    final String idToken = await _idTokenOrEmpty();
    if (idToken.isEmpty && (await _store.readSessionToken()) == null) {
      throw const AlexaNotSignedInException();
    }
    await _household.unlinkVoiceList(idToken);
    await refresh();
    await _analytics.voiceListChanged(from);
  }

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
    flowPhase.dispose();
  }
}
