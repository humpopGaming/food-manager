import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/alexa_link_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGoogle implements GoogleAuthClient {
  GoogleAccount? account;
  @override
  GoogleAccount? get currentAccount => account;
  @override
  Future<GoogleAccount?> signIn() async => account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  Future<void> signOut() async => account = null;
  @override
  Future<String?> idToken() async => account == null ? null : 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => account;
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold() : super();

  VoiceLinkStatus statusToReturn = VoiceLinkStatus(
    email: 'alice@example.com', name: 'Alice', designatedHouseholdId: null,
    designatedListName: null, alexaLinked: false, signedIn: false,
  );
  bool failFetch = false;
  int fetchCalls = 0;
  final List<Map<String, dynamic>> createdAttempts = <Map<String, dynamic>>[];
  final List<LinkStatusResult> linkStatusQueue = <LinkStatusResult>[];
  int linkStatusCalls = 0;

  /// When set, every [linkStatus] call blocks on it — lets a test hold one poll open while a
  /// second confirmation trigger arrives, which is the whole point of the coalescing guard.
  Completer<void>? gate;

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    fetchCalls++;
    if (failFetch) throw HouseholdRequestException(statusCode: 503, body: 'down');
    return statusToReturn;
  }

  @override
  Future<void> createConnectAttempt({
    required String nonce,
    required String codeChallenge,
    required String deviceId,
    String? originatingListId,
    String? originatingListName,
    String? initiatingGoogleSubject,
  }) async {
    createdAttempts.add(<String, dynamic>{
      'nonce': nonce,
      'listId': originatingListId,
      'initiatingGoogleSubject': initiatingGoogleSubject,
    });
  }

  String? lastCodeVerifier;

  int designateCalls = 0;
  final List<String> designatedListIds = <String>[];
  int unlinkCalls = 0;
  String? lastDesignateToken;
  bool failMutation = false;

  @override
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    designateCalls++;
    designatedListIds.add(listId);
    lastDesignateToken = googleIdToken;
    if (failMutation) throw HouseholdRequestException(statusCode: 503, body: 'down');
    return 'h-$listId';
  }

  @override
  Future<void> unlinkVoiceList(String googleIdToken) async {
    unlinkCalls++;
    if (failMutation) throw HouseholdRequestException(statusCode: 503, body: 'down');
  }

  @override
  Future<LinkStatusResult> linkStatus({String? nonce, String? code, String? codeVerifier, String? googleIdToken}) async {
    linkStatusCalls++;
    lastCodeVerifier = codeVerifier;
    if (gate != null) await gate!.future;
    return linkStatusQueue.isEmpty ? LinkStatusResult(status: 'pending') : linkStatusQueue.removeAt(0);
  }
}

class _ThrowingAttemptHousehold extends _FakeHousehold {
  @override
  Future<void> createConnectAttempt({
    required String nonce,
    required String codeChallenge,
    required String deviceId,
    String? originatingListId,
    String? originatingListName,
    String? initiatingGoogleSubject,
  }) async =>
      throw HouseholdRequestException(statusCode: 503, body: 'down');
}

class _RecordingSink implements AnalyticsSink {
  final List<String> events = <String>[];
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async => events.add(name);
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}

  int count(String name) => events.where((String e) => e == name).length;
}

class _NoopLauncher implements UrlLauncher {
  @override
  Future<bool> launch(Uri url) async => true;
}

class _FailingLauncher implements UrlLauncher {
  @override
  Future<bool> launch(Uri url) async => false;
}

class _MapSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  int sessionTokenWrites = 0;
  @override
  Future<String?> read(String key) async => v[key];
  @override
  Future<void> write(String key, String value) async {
    if (key == 'alexa_session_token') sessionTokenWrites++;
    v[key] = value;
  }

  @override
  Future<void> delete(String key) async => v.remove(key);
}

VoiceLinkStatus _linked({String? listId}) => VoiceLinkStatus(
      email: 'alice@example.com', name: 'Alice', designatedHouseholdId: listId,
      designatedListName: listId == null ? null : 'Groceries',
      alexaLinked: true, signedIn: true,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  ({
    AlexaConnectionService svc,
    _FakeHousehold house,
    SessionTokenStore store,
    _MapSecure secure,
    _RecordingSink sink,
    _FakeGoogle google,
  }) build({Duration resumeWindow = const Duration(hours: 1)}) {
    final house = _FakeHousehold();
    final secure = _MapSecure();
    final store = SessionTokenStore(store: secure);
    final sink = _RecordingSink();
    final google = _FakeGoogle();
    final analytics = AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true);
    final link = AlexaLinkService(launcher: _NoopLauncher(), random: Random(1));
    final svc = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: store,
      analytics: analytics,
      googleSignInService: GoogleSignInService(client: google),
      linkService: link,
      resumeWindow: resumeWindow,
    );
    return (svc: svc, house: house, store: store, secure: secure, sink: sink, google: google);
  }

  test('one notifier — all listeners observe the identical status and are notified once', () async {
    final b = build();
    b.house.statusToReturn = _linked(listId: 'h1');
    final seenA = <VoiceLinkStatus?>[];
    final seenB = <VoiceLinkStatus?>[];
    b.svc.status.addListener(() => seenA.add(b.svc.status.value));
    b.svc.status.addListener(() => seenB.add(b.svc.status.value));

    await b.svc.refresh();

    expect(seenA, hasLength(1));
    expect(seenB, hasLength(1));
    expect(identical(seenA.single, seenB.single), isTrue);
  });

  test('offline: a failed refresh keeps the last-known status, marks it stale, never flips to not-connected', () async {
    final b = build();
    b.house.statusToReturn = _linked(listId: 'h1');
    await b.svc.refresh();
    expect(b.svc.status.value!.alexaLinked, isTrue);

    b.house.failFetch = true;
    await b.svc.refresh();

    expect(b.svc.status.value!.alexaLinked, isTrue);
    expect(b.svc.status.value!.isStale, isTrue);
  });

  // ── The FSM itself ─────────────────────────────────────────────────────────
  //
  // Four review rounds of piecemeal patching kept re-opening the same holes because three
  // independent code paths (redirect, resume-poll, fallback identity-poll) each read the pending
  // attempt, polled, and finalized on their own. The service is now the single owner of every
  // transition, all three triggers funnel into one guarded confirmation, and terminal states clear
  // the attempt exactly once.

  group('FSM — transitions', () {
    test('beginConnect resets to idle (the intro screen), clearing a previous terminal state', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'expired'));
      await b.svc.onAppResumed();
      expect(b.svc.flow.value.state, ConnectFlowState.failed);

      b.svc.beginConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'l1', originatingListName: 'L1');

      expect(b.svc.flow.value.state, ConnectFlowState.idle);
      expect(b.svc.flow.value.failureReason, isNull);
    });

    test('startConnect: idle -> starting -> awaitingReturn on a successful launch', () async {
      final b = build();
      final seen = <ConnectFlowState>[];
      b.svc.flow.addListener(() => seen.add(b.svc.flow.value.state));

      final outcome = await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);

      expect(outcome, LaunchOutcome.launched);
      expect(seen, <ConnectFlowState>[ConnectFlowState.starting, ConnectFlowState.awaitingReturn]);
    });

    test('startConnect: a failed launch still awaits a return (the fallback wizard confirms it)', () async {
      final b = build();
      final svc = AlexaConnectionService(
        householdRepository: b.house,
        sessionTokenStore: b.store,
        analytics: AnalyticsService(settingsService: SettingsService(), sink: b.sink, enabled: true),
        linkService: AlexaLinkService(launcher: _FailingLauncher(), random: Random(3)),
      );

      final outcome = await svc.startConnect(entryPoint: ConnectEntryPoint.settings);

      expect(outcome, LaunchOutcome.noAlexaApp);
      expect(svc.flow.value.state, ConnectFlowState.awaitingReturn);
      expect(b.sink.events, contains('alexa_fallback_shown'));
    });

    test('startConnect: a repository failure registering the attempt goes to failed(network)', () async {
      final b = build();
      final svc = AlexaConnectionService(
        householdRepository: _ThrowingAttemptHousehold(),
        sessionTokenStore: b.store,
        analytics: AnalyticsService(settingsService: SettingsService(), sink: b.sink, enabled: true),
        linkService: AlexaLinkService(launcher: _NoopLauncher(), random: Random(4)),
      );

      final outcome = await svc.startConnect(entryPoint: ConnectEntryPoint.settings);

      expect(outcome, LaunchOutcome.launchFailed);
      expect(svc.flow.value.state, ConnectFlowState.failed);
      expect(svc.flow.value.failureReason, ConnectFailureReason.network);
    });

    test('a confirmation in flight is observable as confirming, then succeeded', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
      ));
      b.house.gate = Completer<void>();

      final Future<bool> confirming = b.svc.onAppResumed();
      await Future<void>.delayed(Duration.zero);
      expect(b.svc.flow.value.state, ConnectFlowState.confirming);

      b.house.gate!.complete();
      expect(await confirming, isTrue);
      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
    });

    test('a still-pending poll returns to awaitingReturn, keeping the attempt for the next resume', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'pending'));

      expect(await b.svc.onAppResumed(), isFalse);

      expect(b.svc.flow.value.state, ConnectFlowState.awaitingReturn);
      expect(await b.store.readPendingAttempt(), isNotNull);
    });

    test('abandonFlow: a page backing out of the fallback wizard reaches abandoned via the service', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);

      await b.svc.abandonFlow();

      expect(b.svc.flow.value.state, ConnectFlowState.abandoned);
      expect(await b.store.readPendingAttempt(), isNull);
      expect(b.sink.count('alexa_connect_abandoned'), 1);
    });

    test('abandonFlow is idempotent — a second call emits no second abandonment', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);

      await b.svc.abandonFlow();
      await b.svc.abandonFlow();

      expect(b.sink.count('alexa_connect_abandoned'), 1);
    });

    test('abandonFlow after success does not undo the success', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
      ));
      await b.svc.onAppResumed();

      await b.svc.abandonFlow();

      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
      expect(b.sink.count('alexa_connect_abandoned'), 0);
    });

    test('the resume window elapsing abandons the attempt exactly once', () async {
      final b = build(resumeWindow: const Duration(milliseconds: 1));
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      await Future<void>.delayed(const Duration(milliseconds: 5));

      await b.svc.onAppResumed();
      await b.svc.onAppResumed();

      expect(b.svc.flow.value.state, ConnectFlowState.abandoned);
      expect(b.sink.count('alexa_connect_abandoned'), 1);
      expect(await b.store.readPendingAttempt(), isNull);
      expect(b.house.linkStatusCalls, 0);
    });
  });

  group('FSM — one confirmation, one finalize (the coalescing guard)', () {
    test('concurrent redirect + resume-poll: one poll, one finalize, one success, one set of analytics', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1', originatingListName: 'Groceries');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok-1', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
      ));
      b.house.gate = Completer<void>();

      // Both triggers fire while neither has completed — the exact interleaving that used to
      // double-write the session token, double-fire the funnel, and then show a spurious
      // "didn't finish" over a successful connect because poll B hit an already-consumed nonce.
      final Future<bool> redirect = b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));
      final Future<bool> resume = b.svc.onAppResumed();
      b.house.gate!.complete();
      await Future.wait<bool>(<Future<bool>>[redirect, resume]);

      expect(b.house.linkStatusCalls, 1, reason: 'the second trigger must join the in-flight confirm');
      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
      expect(b.secure.sessionTokenWrites, 1, reason: 'exactly one session-token write');
      expect(b.sink.count('alexa_link_confirmed'), 1);
      expect(b.sink.count('alexa_voice_list_set'), 1);
      expect(b.sink.count('alexa_connect_completed'), 1);
      expect(b.sink.count('alexa_connect_failed'), 0);
      expect(b.sink.count('alexa_reconciliation_shown'), 0);
    });

    test('both concurrent callers observe the same outcome', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok-1', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
      ));
      b.house.gate = Completer<void>();

      final Future<bool> redirect = b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));
      final Future<bool> resume = b.svc.onAppResumed();
      b.house.gate!.complete();

      expect(await redirect, isTrue);
      expect(await resume, isTrue);
    });

    test('a redelivered App Link for an already-finalized nonce does not re-finalize', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok-1', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
      ));
      final Uri link = Uri.parse('https://x/alexa/linked?code=c&state=$nonce');
      await b.svc.handleIncomingLink(link);
      final int pollsAfterFirst = b.house.linkStatusCalls;

      // Android redelivers the same verified App Link (relaunch from recents, a second intent).
      await b.svc.handleIncomingLink(link);

      expect(b.house.linkStatusCalls, pollsAfterFirst);
      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
      expect(b.sink.count('alexa_link_confirmed'), 1);
      expect(b.sink.count('alexa_connect_completed'), 1);
      expect(b.sink.count('alexa_connect_failed'), 0);
      expect(b.secure.sessionTokenWrites, 1);
    });

    test('a resume-poll after a completed redirect neither re-polls nor shows a failure over it', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok-1', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
      ));
      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      // The attempt is gone, so the resume-poll has nothing to poll — it must not invent one.
      await b.svc.onAppResumed();

      expect(b.house.linkStatusCalls, 1);
      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
      expect(b.sink.count('alexa_connect_abandoned'), 0);
    });
  });

  group('FSM — ownership signal for the cold-start refresh', () {
    test('a link with no code/state does not claim ownership', () async {
      final b = build();
      expect(await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked')), isFalse);
    });

    test('a link whose state does not match the stored attempt does not claim ownership', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');

      expect(await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=someone-elses')), isFalse);
      expect(b.house.linkStatusCalls, 0);
    });

    test('a link arriving with no stored attempt at all does not claim ownership', () async {
      final b = build();
      expect(await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=n')), isFalse);
    });

    test('a corrupt stored attempt is cleared, resets to idle, and does not claim ownership', () async {
      final b = build();
      b.secure.v['alexa_pending_connect_attempt'] = 'not-json';

      expect(await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=n')), isFalse);

      expect(b.svc.flow.value.state, ConnectFlowState.idle);
      expect(b.secure.v.containsKey('alexa_pending_connect_attempt'), isFalse);
    });

    test('a successful confirmation claims ownership (it already refreshed status)', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
      ));

      expect(await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce')), isTrue);
    });

    test('a terminal failure does not claim ownership — the caller must still refresh status', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'expired'));

      expect(await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce')), isFalse);
      expect(b.svc.flow.value.state, ConnectFlowState.failed);
    });
  });

  group('resume-poll (SC-003)', () {
    test('never polls when no attempt is pending', () async {
      final b = build();
      expect(await b.svc.onAppResumed(), isFalse);
      expect(b.house.linkStatusCalls, 0);
    });

    test('resume/refresh race: onAppResumed returns true after finalizing, and maybeRefresh then debounces', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1', originatingListName: 'Groceries');
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok-1', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
      ));

      final bool finalized = await b.svc.onAppResumed();
      expect(finalized, isTrue);
      final int afterFinalize = b.house.fetchCalls;

      await b.svc.maybeRefresh();
      expect(b.house.fetchCalls, afterFinalize);
      expect(b.svc.status.value!.alexaLinked, isTrue);
    });

    test('maybeRefresh: refreshes once the debounce interval has passed', () async {
      final b = build();
      b.house.statusToReturn = _linked(listId: 'h1');
      await b.svc.maybeRefresh(minInterval: Duration.zero);
      await b.svc.maybeRefresh(minInterval: Duration.zero);
      expect(b.house.fetchCalls, 2);
    });

    test('polls while pending, resolves a completed link, stores the session token', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1', originatingListName: 'Groceries');
      expect(b.house.createdAttempts, hasLength(1));

      b.house.linkStatusQueue.add(LinkStatusResult(status: 'pending'));
      await b.svc.onAppResumed();
      expect(b.svc.flow.value.state, isNot(ConnectFlowState.succeeded));

      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok-1', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
      ));
      await b.svc.onAppResumed();

      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
      expect(await b.store.readSessionToken(), 'tok-1');
      expect(await b.store.readPendingAttempt(), isNull);
      expect(b.sink.events, contains('alexa_connect_completed'));
    });

    test('sends the persisted PKCE verifier (F1)', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'pending'));

      await b.svc.onAppResumed();

      expect(b.house.lastCodeVerifier, isNotNull);
      expect(b.house.lastCodeVerifier, isNotEmpty);
    });

    test('routes invalid_grant to failed(pkceMismatch) and clears the attempt', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'invalid_grant'));

      expect(await b.svc.onAppResumed(), isFalse);

      expect(b.svc.flow.value.state, ConnectFlowState.failed);
      expect(b.svc.flow.value.failureReason, ConnectFailureReason.pkceMismatch);
      expect(await b.store.readPendingAttempt(), isNull);
      expect(b.sink.count('alexa_connect_failed'), 1);
    });

    test('process death then a different completing identity still raises reconciliation (F3)', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      expect(b.house.createdAttempts.single['initiatingGoogleSubject'], 'alice@example.com');

      final house2 = _FakeHousehold();
      final google2 = _FakeGoogle()..account = const GoogleAccount(email: 'bob@example.com', name: 'Bob');
      final svc2 = AlexaConnectionService(
        householdRepository: house2,
        sessionTokenStore: b.store,
        analytics: AnalyticsService(settingsService: SettingsService(), sink: b.sink, enabled: true),
        googleSignInService: GoogleSignInService(client: google2),
        linkService: AlexaLinkService(launcher: _NoopLauncher(), random: Random(2)),
      );
      final bob = VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: true, signedIn: true);
      house2.statusToReturn = bob;
      house2.linkStatusQueue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok', voiceLinkStatus: bob));

      await svc2.onAppResumed();

      expect(svc2.flow.value.state, ConnectFlowState.needsReconciliation);
    });
  });

  test('redirect path: an incoming App Link with code+state exchanges and updates the notifier', () async {
    final b = build();
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    final nonce = b.house.createdAttempts.single['nonce'] as String;

    b.house.statusToReturn = _linked(listId: 'h1');
    b.house.linkStatusQueue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok-2', voiceListSet: 'auto'));

    await b.svc.handleIncomingLink(Uri.parse('https://api.example.com/alexa/linked?code=abc&state=$nonce'));

    expect(b.svc.status.value!.alexaLinked, isTrue);
    expect(await b.store.readSessionToken(), 'tok-2');
  });

  test('redirect path with a terminal status clears the attempt and routes to failed', () async {
    final b = build();
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    final nonce = b.house.createdAttempts.single['nonce'] as String;
    b.house.linkStatusQueue.add(LinkStatusResult(status: 'expired'));

    await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

    expect(b.svc.flow.value.state, ConnectFlowState.failed);
    expect(b.svc.flow.value.failureReason, ConnectFailureReason.expiredNonce);
    expect(await b.store.readPendingAttempt(), isNull);
  });

  group('Workstream E — service owns designate/stop-using orchestration', () {
    test('designateVoiceList: guard → repo → refresh → analytics on success', () async {
      final b = build();
      await b.google.signIn();
      b.house.statusToReturn = _linked(listId: 'h-l1');
      final id = await b.svc.designateVoiceList('l1', from: AnalyticsEntryPoint.listDrawer);
      expect(id, 'h-l1');
      expect(b.house.designateCalls, 1);
      expect(b.house.lastDesignateToken, isNotEmpty);
      expect(b.svc.status.value!.alexaLinked, isTrue);
      expect(b.sink.events, contains('alexa_voice_list_changed'));
    });

    test('designateVoiceList: throws AlexaNotSignedInException when no identity, does not call the repo', () async {
      final b = build();
      await expectLater(
        b.svc.designateVoiceList('l1', from: AnalyticsEntryPoint.listDrawer),
        throwsA(isA<AlexaNotSignedInException>()),
      );
      expect(b.house.designateCalls, 0);
    });

    test('stopUsingVoiceList: rethrows a repo failure (page shows the error, busy flag released)', () async {
      final b = build();
      await b.google.signIn();
      b.house.failMutation = true;
      await expectLater(
        b.svc.stopUsingVoiceList(from: AnalyticsEntryPoint.settings),
        throwsA(isA<HouseholdRequestException>()),
      );
      expect(b.house.unlinkCalls, 1);
    });

    test('F1: designateVoiceList proceeds on a stored session token with no Google idToken', () async {
      final b = build();
      await b.store.writeSessionToken('sess-1');
      b.house.statusToReturn = _linked(listId: 'h-l1');
      await b.svc.designateVoiceList('l1', from: AnalyticsEntryPoint.listDrawer);
      expect(b.house.designateCalls, 1);
    });

    test('F1: stopUsingVoiceList proceeds on a stored session token with no Google idToken', () async {
      final b = build();
      await b.store.writeSessionToken('sess-1');
      await b.svc.stopUsingVoiceList(from: AnalyticsEntryPoint.settings);
      expect(b.house.unlinkCalls, 1);
    });

    test('F1: still throws AlexaNotSignedInException when there is neither idToken nor session', () async {
      final b = build();
      await expectLater(
        b.svc.stopUsingVoiceList(from: AnalyticsEntryPoint.settings),
        throwsA(isA<AlexaNotSignedInException>()),
      );
      expect(b.house.unlinkCalls, 0);
    });

    test('F3: markSignedOut resets status to signed-out; drawerAlexaState is notConnected', () {
      final b = build();
      b.svc.status.value = _linked(listId: 'h1');
      b.svc.markSignedOut();
      expect(b.svc.status.value!.alexaLinked, isFalse);
      expect(b.svc.status.value!.signedIn, isFalse);
      expect(b.svc.status.value!.email, isEmpty);
      expect(b.svc.status.value!.isStale, isFalse);
      expect(drawerAlexaState(b.svc.status.value, 'h1'), DrawerAlexaState.notConnected);
    });
  });

  group('drawerAlexaState (pure)', () {
    VoiceLinkStatus s({bool linked = true, String? designatedId, String? designatedName}) => VoiceLinkStatus(
          email: 'a@b.c', name: 'A', designatedHouseholdId: designatedId, designatedListName: designatedName,
          alexaLinked: linked, signedIn: linked,
        );

    test('notConnected when null or not linked', () {
      expect(drawerAlexaState(null, 'h1'), DrawerAlexaState.notConnected);
      expect(drawerAlexaState(s(linked: false), 'h1'), DrawerAlexaState.notConnected);
    });

    test('thisList when this list is the designated one', () {
      expect(drawerAlexaState(s(designatedId: 'h1', designatedName: 'A'), 'h1'), DrawerAlexaState.thisList);
    });

    test('otherList when a different list is designated', () {
      expect(drawerAlexaState(s(designatedId: 'h2', designatedName: 'B'), 'h1'), DrawerAlexaState.otherList);
    });

    test('noListChosen when linked with no designation', () {
      expect(drawerAlexaState(s(designatedId: null), 'h1'), DrawerAlexaState.noListChosen);
    });

    test('F: a list with no householdId can never be the designated one', () {
      expect(drawerAlexaState(s(designatedId: 'h1'), null), DrawerAlexaState.otherList);
    });

    test('the four states are exhaustive — every DrawerAlexaState value is reachable', () {
      final produced = <DrawerAlexaState>{
        drawerAlexaState(null, 'h1'),
        drawerAlexaState(s(designatedId: 'h1'), 'h1'),
        drawerAlexaState(s(designatedId: 'h2'), 'h1'),
        drawerAlexaState(s(designatedId: null), 'h1'),
      };
      expect(produced, DrawerAlexaState.values.toSet());
    });
  });

  test('deleted voice list: designation cleared server-side -> every view shows noListChosen, no error', () async {
    final b = build();
    b.house.statusToReturn = _linked(listId: 'h1');
    await b.svc.refresh();
    expect(drawerAlexaState(b.svc.status.value, 'h1'), DrawerAlexaState.thisList);

    b.house.statusToReturn = _linked(listId: null);
    await b.svc.refresh();

    expect(b.svc.status.value!.alexaLinked, isTrue);
    expect(drawerAlexaState(b.svc.status.value, 'h1'), DrawerAlexaState.noListChosen);
    expect(drawerAlexaState(b.svc.status.value, 'h9'), DrawerAlexaState.noListChosen);
  });

  group('reconciliation (US5)', () {
    test('a completing identity != current raises needsReconciliation (server-reported)', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: true, signedIn: true);
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', identityChanged: true, previousGoogleSubject: 'sub-alice',
      ));

      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      expect(b.svc.flow.value.state, ConnectFlowState.needsReconciliation);
      expect(b.svc.lastIdentityChanged, isTrue);
      expect(b.sink.count('alexa_reconciliation_shown'), 1);
      expect(b.sink.count('alexa_connect_completed'), 0);
    });

    test('local email mismatch raises reconciliation even when the server says identityChanged: false', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      final bob = VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: true, signedIn: true);
      b.house.statusToReturn = bob;
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', identityChanged: false, voiceLinkStatus: bob,
      ));

      await b.svc.onAppResumed();

      expect(b.svc.flow.value.state, ConnectFlowState.needsReconciliation);
    });

    test('F: a casing-only identity difference does NOT raise reconciliation (OrdinalIgnoreCase parity)', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'Alice@Example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      final alice = VoiceLinkStatus(email: 'alice@example.com', name: 'Alice', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: true, signedIn: true);
      b.house.statusToReturn = alice;
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', identityChanged: false, voiceLinkStatus: alice,
      ));

      await b.svc.onAppResumed();

      expect(b.svc.flow.value.state, isNot(ConnectFlowState.needsReconciliation));
    });

    test('F012-3: a server identity_mismatch (409) raises reconciliation, mints no session, clears the attempt', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'identity_mismatch', identityChanged: true,
        previousGoogleSubject: 'alice@example.com',
      ));

      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      expect(b.svc.flow.value.state, ConnectFlowState.needsReconciliation);
      expect(b.svc.lastMismatchWasHardRejection, isTrue);
      expect(await b.store.readSessionToken(), isNull);
      expect(await b.store.readPendingAttempt(), isNull);
    });

    // After a hard 409 the server minted NO session token and never refreshed with the completing
    // account, so "adopt" cannot be satisfied by refresh()/_setState(succeeded) — that reports the
    // initiating account (or a 401) while every other Alexa view shows "not connected" (SC-002).
    // adoptNew must instead re-run the connect flow so the user actually re-authenticates as the
    // completing account. The 409 discloses nothing about that account, so the restart carries no
    // login_hint and no initiating identity.
    test('F012-3: adoptNew after a hard 409 restarts the connect flow — it does NOT report success', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1', originatingListName: 'Groceries');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'identity_mismatch', identityChanged: true,
      ));
      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      await b.svc.resolveReconciliation(ReconciliationChoice.adoptNew);

      expect(b.svc.flow.value.state, ConnectFlowState.awaitingReturn,
          reason: 'a fresh connect attempt, not succeeded');
      expect(b.svc.flow.value.state, isNot(ConnectFlowState.succeeded));
      expect(b.house.createdAttempts, hasLength(2), reason: 'adoptNew after a hard 409 restarts the flow');
      expect(b.house.createdAttempts.last['listId'], 'h1', reason: 'the originating list survives the restart');
      expect(b.house.createdAttempts.last['initiatingGoogleSubject'], isNull,
          reason: 'no login_hint — the 409 discloses nothing about the completing account');
      expect(await b.store.readSessionToken(), isNull);
      expect(b.sink.count('alexa_reconciliation_resolved'), 1);
      expect(b.sink.count('alexa_connect_completed'), 0);
    });

    test('adoptNew after a soft mismatch keeps the minted session and completes', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: true, signedIn: true);
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok-b', identityChanged: true, previousGoogleSubject: 'alice@example.com',
      ));
      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      await b.svc.resolveReconciliation(ReconciliationChoice.adoptNew);

      expect(await b.store.readSessionToken(), 'tok-b');
      expect(b.house.createdAttempts, hasLength(1));
      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
      expect(b.sink.count('alexa_connect_completed'), 1);
    });

    test('relinkCurrent discards the session and restarts with the original identity as login_hint', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1', originatingListName: 'Groceries');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: true, signedIn: true);
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok-b', identityChanged: true, previousGoogleSubject: 'alice@example.com',
      ));
      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));
      expect(await b.store.readSessionToken(), 'tok-b');

      await b.svc.resolveReconciliation(ReconciliationChoice.relinkCurrent);

      expect(await b.store.readSessionToken(), isNull);
      expect(b.sink.events, contains('alexa_reconciliation_resolved'));
      expect(b.house.createdAttempts, hasLength(2));
      // The restart carries the *original* initiating identity, and the originating list survives.
      expect(b.house.createdAttempts.last['initiatingGoogleSubject'], 'alice@example.com');
      expect(b.house.createdAttempts.last['listId'], 'h1');
    });

    test('a cold-resume reconciliation restores the entry point and originating list from the attempt', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1', originatingListName: 'Groceries');

      // Process death: a brand-new service instance sharing only the secure store.
      final house2 = _FakeHousehold();
      final svc2 = AlexaConnectionService(
        householdRepository: house2,
        sessionTokenStore: b.store,
        analytics: AnalyticsService(settingsService: SettingsService(), sink: b.sink, enabled: true),
        googleSignInService: GoogleSignInService(
            client: _FakeGoogle()..account = const GoogleAccount(email: 'alice@example.com', name: 'Alice')),
        linkService: AlexaLinkService(launcher: _NoopLauncher(), random: Random(7)),
      );
      house2.linkStatusQueue.add(LinkStatusResult(
        status: 'identity_mismatch', identityChanged: true,
      ));
      await svc2.onAppResumed();
      expect(svc2.flow.value.state, ConnectFlowState.needsReconciliation);

      await svc2.resolveReconciliation(ReconciliationChoice.relinkCurrent);

      expect(house2.createdAttempts, hasLength(1));
      expect(house2.createdAttempts.single['listId'], 'h1');
      expect(house2.createdAttempts.single['initiatingGoogleSubject'], 'alice@example.com');
    });

    test('matching identity shows no reconciliation', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', identityChanged: false,
        voiceLinkStatus: VoiceLinkStatus(email: 'alice@example.com', name: 'Alice', designatedHouseholdId: 'h1',
            designatedListName: 'Groceries', alexaLinked: true, signedIn: true),
      ));

      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
    });
  });

  group('fallback wizard (by-identity confirmation)', () {
    test('confirmViaIdentity success clears any pending connect attempt and succeeds', () async {
      final b = build();
      await b.google.signIn();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'l1');
      expect(await b.store.readPendingAttempt(), isNotNull);
      b.house.statusToReturn = _linked(listId: 'h1');
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', voiceLinkStatus: _linked(listId: 'h1'),
      ));

      final bool ok = await b.svc.confirmViaIdentity(entryPoint: ConnectEntryPoint.list);

      expect(ok, isTrue);
      expect(await b.store.readPendingAttempt(), isNull);
      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
      expect(b.sink.count('alexa_connect_completed'), 1);
    });

    test('confirmViaIdentity finalizes at most once per journey', () async {
      final b = build();
      await b.google.signIn();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'l1');
      b.house.statusToReturn = _linked(listId: 'h1');
      for (int i = 0; i < 2; i++) {
        b.house.linkStatusQueue.add(LinkStatusResult(
          status: 'linked', sessionToken: 'tok', voiceLinkStatus: _linked(listId: 'h1'),
        ));
      }

      await b.svc.confirmViaIdentity(entryPoint: ConnectEntryPoint.list);
      await b.svc.confirmViaIdentity(entryPoint: ConnectEntryPoint.list);

      expect(b.sink.count('alexa_link_confirmed'), 1);
      expect(b.sink.count('alexa_connect_completed'), 1);
    });

    test('confirmViaIdentity with no identity returns false and changes no state', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);

      expect(await b.svc.confirmViaIdentity(entryPoint: ConnectEntryPoint.settings), isFalse);

      expect(b.svc.flow.value.state, ConnectFlowState.awaitingReturn);
    });

    test('confirmViaIdentity: a not-linked answer reports the failure without wiping the journey', () async {
      final b = build();
      await b.google.signIn();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'not_linked'));

      expect(await b.svc.confirmViaIdentity(entryPoint: ConnectEntryPoint.settings), isFalse);

      expect(b.sink.count('alexa_connect_failed'), 1);
      expect(b.svc.flow.value.state, ConnectFlowState.awaitingReturn);
    });

    test('confirmViaIdentity routes a differing completing identity to reconciliation', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      b.house.statusToReturn = VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: true, signedIn: true);
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', identityChanged: true, previousGoogleSubject: 'alice@example.com',
      ));

      await b.svc.confirmViaIdentity(entryPoint: ConnectEntryPoint.settings);

      expect(b.svc.flow.value.state, ConnectFlowState.needsReconciliation);
      expect(b.sink.count('alexa_reconciliation_shown'), 1);
      expect(b.sink.count('alexa_connect_completed'), 0);
    });
  });

  test('designation on success: a non-owned originating list surfaces not_owner', () async {
    final b = build();
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    final nonce = b.house.createdAttempts.single['nonce'] as String;
    b.house.linkStatusQueue.add(LinkStatusResult(
      status: 'linked', sessionToken: 't', designationSkipped: 'not_owner', voiceListSet: null,
    ));

    await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

    expect(b.svc.lastDesignationSkipped, 'not_owner');
  });

  // ── PART 3: connect-from-a-local-only-list must not land in an invisible empty household ──
  group('local-only originating list (PART 3)', () {
    test('voiceListSet == pending_local designates the originating list via the seeding path', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'local-1', originatingListName: 'Groceries');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = _linked(listId: 'h-local-1');
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok', voiceListSet: 'pending_local'));

      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      expect(b.house.designatedListIds, <String>['local-1'],
          reason: 'the seeding designate path uploads the list items and records the household id locally');
      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
      expect(b.svc.needsVoiceListPrompt, isFalse);
      expect(b.sink.count('alexa_voice_list_set'), 1);
      expect(b.sink.count('alexa_connect_completed'), 1);
      // The originating list is now the designated one, so its own drawer says "using this list"
      // rather than naming it as some *other* list Alexa is using.
      expect(drawerAlexaState(b.svc.status.value, 'h-local-1'), DrawerAlexaState.thisList);
    });

    test('a failed local designation still completes the connect, prompting for a voice list', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'local-1', originatingListName: 'Groceries');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.failMutation = true;
      b.house.statusToReturn = _linked(listId: null);
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok', voiceListSet: 'pending_local'));

      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      expect(b.svc.flow.value.state, ConnectFlowState.succeeded);
      expect(b.svc.needsVoiceListPrompt, isTrue);
    });
  });
}
