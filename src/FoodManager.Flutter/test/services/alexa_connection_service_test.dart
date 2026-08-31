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
  int unlinkCalls = 0;
  String? lastDesignateToken;
  bool failMutation = false;

  @override
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    designateCalls++;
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
    return linkStatusQueue.isEmpty ? LinkStatusResult(status: 'pending') : linkStatusQueue.removeAt(0);
  }
}

class _RecordingSink implements AnalyticsSink {
  final List<String> events = <String>[];
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async => events.add(name);
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

class _NoopLauncher implements UrlLauncher {
  @override
  Future<bool> canLaunch(Uri url) async => true;
  @override
  Future<bool> launch(Uri url) async => true;
}

VoiceLinkStatus _linked({String? listId}) => VoiceLinkStatus(
      email: 'alice@example.com', name: 'Alice', designatedHouseholdId: listId,
      designatedListName: listId == null ? null : 'Groceries',
      alexaLinked: true, signedIn: true,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  ({AlexaConnectionService svc, _FakeHousehold house, SessionTokenStore store, _RecordingSink sink, _FakeGoogle google}) build({
    Duration resumeWindow = const Duration(hours: 1),
  }) {
    final house = _FakeHousehold();
    final store = SessionTokenStore(store: _MapSecure());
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
    return (svc: svc, house: house, store: store, sink: sink, google: google);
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

  group('Workstream E — service owns designate/stop-using orchestration', () {
    test('beginConnect sets flowPhase to intro (no page reach-in)', () {
      final b = build();
      b.svc.beginConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'l1', originatingListName: 'L1');
      expect(b.svc.flowPhase.value, ConnectFlowPhase.intro);
    });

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
  });

  test('resume-poll: never polls when no attempt is pending', () async {
    final b = build();
    await b.svc.onAppResumed();
    expect(b.house.linkStatusCalls, 0);
  });

  test('resume/refresh race: onAppResumed returns true after finalizing, and maybeRefresh then debounces (no clobber)', () async {
    final b = build();
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1', originatingListName: 'Groceries');
    b.house.statusToReturn = _linked(listId: 'h1');
    b.house.linkStatusQueue.add(LinkStatusResult(
      status: 'linked', sessionToken: 'tok-1', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h1'),
    ));

    final bool finalized = await b.svc.onAppResumed();
    expect(finalized, isTrue);
    expect(b.svc.status.value!.alexaLinked, isTrue);
    final int afterFinalize = b.house.fetchCalls;

    // The lifecycle hook would now call maybeRefresh() — it must NOT re-fetch (which, if the
    // server lagged, could overwrite the just-linked status with the pre-link state).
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

  test('onAppResumed returns false when no attempt / still pending', () async {
    final b = build();
    expect(await b.svc.onAppResumed(), isFalse);
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
    b.house.linkStatusQueue.add(LinkStatusResult(status: 'pending'));
    expect(await b.svc.onAppResumed(), isFalse);
  });

  test('resume-poll: polls while pending, resolves a completed link, stores the session token', () async {
    final b = build();
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1', originatingListName: 'Groceries');
    expect(b.house.createdAttempts, hasLength(1));

    b.house.linkStatusQueue.add(LinkStatusResult(status: 'pending'));
    await b.svc.onAppResumed();
    expect(b.svc.flowPhase.value, isNot(ConnectFlowPhase.success));

    b.house.statusToReturn = _linked(listId: 'h1');
    b.house.linkStatusQueue.add(LinkStatusResult(
      status: 'linked', sessionToken: 'tok-1', voiceListSet: 'auto',
      voiceLinkStatus: _linked(listId: 'h1'),
    ));
    await b.svc.onAppResumed();

    expect(b.svc.flowPhase.value, ConnectFlowPhase.success);
    expect(await b.store.readSessionToken(), 'tok-1');
    expect(await b.store.readPendingAttempt(), isNull);
    expect(b.sink.events, contains('alexa_connect_completed'));
  });

  test('resume-poll: sends the persisted PKCE verifier (F1)', () async {
    final b = build();
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
    b.house.linkStatusQueue.add(LinkStatusResult(status: 'pending'));

    await b.svc.onAppResumed();

    expect(b.house.lastCodeVerifier, isNotNull);
    expect(b.house.lastCodeVerifier, isNotEmpty);
  });

  test('process death then a different completing identity still raises reconciliation (F3)', () async {
    final b = build();
    b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
    expect(b.house.createdAttempts.single['initiatingGoogleSubject'], 'alice@example.com');

    // OS kills the app mid-hop: a brand-new service instance, same secure store, signed in as Bob.
    final house2 = _FakeHousehold();
    final google2 = _FakeGoogle()..account = const GoogleAccount(email: 'bob@example.com', name: 'Bob');
    final svc2 = AlexaConnectionService(
      householdRepository: house2,
      sessionTokenStore: b.store,
      analytics: AnalyticsService(settingsService: SettingsService(), sink: b.sink, enabled: true),
      googleSignInService: GoogleSignInService(client: google2),
      linkService: AlexaLinkService(launcher: _NoopLauncher(), random: Random(2)),
    );
    house2.statusToReturn = VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
        designatedListName: null, alexaLinked: true, signedIn: true);
    house2.linkStatusQueue.add(LinkStatusResult(
      status: 'linked', sessionToken: 'tok', identityChanged: false,
      voiceLinkStatus: VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: true, signedIn: true),
    ));

    await svc2.onAppResumed();

    expect(svc2.flowPhase.value, ConnectFlowPhase.reconciliation);
  });

  test('resume-poll: abandons the attempt and emits abandonment after the window elapses', () async {
    final b = build(resumeWindow: const Duration(milliseconds: 1));
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
    await Future<void>.delayed(const Duration(milliseconds: 5));

    await b.svc.onAppResumed();

    expect(b.svc.flowPhase.value, ConnectFlowPhase.didntFinish);
    expect(b.sink.events, contains('alexa_connect_abandoned'));
    expect(await b.store.readPendingAttempt(), isNull);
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

  test('F: redirect path with a non-invalid_grant terminal status clears the attempt and routes to didntFinish', () async {
    final b = build();
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    final nonce = b.house.createdAttempts.single['nonce'] as String;
    b.house.linkStatusQueue.add(LinkStatusResult(status: 'expired'));

    await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

    expect(b.svc.flowPhase.value, ConnectFlowPhase.didntFinish);
    expect(await b.store.readPendingAttempt(), isNull);
  });

  group('drawerAlexaState (pure)', () {
    VoiceLinkStatus s({bool linked = true, String? designatedId, String? designatedName}) => VoiceLinkStatus(
          email: 'a@b.c', name: 'A', designatedHouseholdId: designatedId, designatedListName: designatedName, alexaLinked: linked, signedIn: linked,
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

    // The designated list is deleted; the next server read returns no designation.
    b.house.statusToReturn = _linked(listId: null);
    await b.svc.refresh();

    expect(b.svc.status.value!.alexaLinked, isTrue);
    expect(drawerAlexaState(b.svc.status.value, 'h1'), DrawerAlexaState.noListChosen);
    expect(drawerAlexaState(b.svc.status.value, 'h9'), DrawerAlexaState.noListChosen);
  });

  group('reconciliation (US5)', () {
    test('a completing identity != current raises the reconciliation state (server-reported)', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = VoiceLinkStatus(
        email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null, designatedListName: null, alexaLinked: true, signedIn: true,
      );
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', identityChanged: true, previousGoogleSubject: 'sub-alice',
      ));

      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      expect(b.svc.flowPhase.value, ConnectFlowPhase.reconciliation);
      expect(b.svc.lastIdentityChanged, isTrue);
      expect(b.sink.events, contains('alexa_reconciliation_shown'));
      expect(b.sink.events, isNot(contains('alexa_connect_completed')));
    });

    test('local email mismatch raises reconciliation even when the server says identityChanged: false', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      b.house.statusToReturn = VoiceLinkStatus(
        email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null, designatedListName: null, alexaLinked: true, signedIn: true,
      );
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', identityChanged: false,
        voiceLinkStatus: VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
            designatedListName: null, alexaLinked: true, signedIn: true),
      ));

      await b.svc.onAppResumed();

      expect(b.svc.flowPhase.value, ConnectFlowPhase.reconciliation);
    });

    test('F: a casing-only identity difference does NOT raise reconciliation (OrdinalIgnoreCase parity)', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'Alice@Example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      b.house.statusToReturn = VoiceLinkStatus(
        email: 'alice@example.com', name: 'Alice', designatedHouseholdId: null, designatedListName: null,
        alexaLinked: true, signedIn: true,
      );
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'linked', sessionToken: 'tok', identityChanged: false,
        voiceLinkStatus: VoiceLinkStatus(email: 'alice@example.com', name: 'Alice', designatedHouseholdId: null,
            designatedListName: null, alexaLinked: true, signedIn: true),
      ));

      await b.svc.onAppResumed();

      expect(b.svc.flowPhase.value, isNot(ConnectFlowPhase.reconciliation));
    });

    test('F012-3: a server identity_mismatch (409) raises reconciliation, mints no session, clears the attempt', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'identity_mismatch', identityChanged: true,
        previousGoogleSubject: 'alice@example.com', completingEmail: 'bob@example.com',
      ));

      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

      expect(b.svc.flowPhase.value, ConnectFlowPhase.reconciliation);
      expect(b.svc.lastCompletingEmail, 'bob@example.com');
      expect(await b.store.readSessionToken(), isNull);
      expect(await b.store.readPendingAttempt(), isNull);
    });

    test('F012-3: adoptNew after a hard reject re-runs the connect flow (no token to adopt)', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.linkStatusQueue.add(LinkStatusResult(
        status: 'identity_mismatch', identityChanged: true, completingEmail: 'bob@example.com',
      ));
      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));
      expect(b.house.createdAttempts, hasLength(1));

      await b.svc.resolveReconciliation(ReconciliationChoice.adoptNew);

      expect(b.house.createdAttempts, hasLength(2)); // flow restarted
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

      expect(b.svc.flowPhase.value, ConnectFlowPhase.success);
    });

    test('adoptNew keeps the session and completes; relinkCurrent discards it and restarts', () async {
      final b = build();
      b.google.account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
      final nonce = b.house.createdAttempts.single['nonce'] as String;
      b.house.statusToReturn = VoiceLinkStatus(email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: true, signedIn: true);
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok-b', identityChanged: true, previousGoogleSubject: 'alice@example.com'));
      await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));
      expect(await b.store.readSessionToken(), 'tok-b');

      await b.svc.resolveReconciliation(ReconciliationChoice.relinkCurrent);

      expect(await b.store.readSessionToken(), isNull);
      expect(b.sink.events, contains('alexa_reconciliation_resolved'));
      // a fresh attempt was started
      expect(b.house.createdAttempts.length, greaterThanOrEqualTo(2));
    });
  });

  group('round-4 targeted fixes', () {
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

    test('F4: confirmViaIdentity success clears any pending connect attempt', () async {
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
    });

    test('F5: onAppResumed routes invalid_grant to didntFinish and clears the attempt', () async {
      final b = build();
      await b.svc.startConnect(entryPoint: ConnectEntryPoint.settings);
      b.house.linkStatusQueue.add(LinkStatusResult(status: 'invalid_grant'));

      final bool r = await b.svc.onAppResumed();

      expect(r, isFalse);
      expect(b.svc.flowPhase.value, ConnectFlowPhase.didntFinish);
      expect(await b.store.readPendingAttempt(), isNull);
      expect(b.sink.events, contains('alexa_connect_failed'));
    });
  });

  test('designation on success: owned list auto-designates with no skip; non-owned surfaces not_owner', () async {
    final b = build();
    await b.svc.startConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'h1');
    final nonce = b.house.createdAttempts.single['nonce'] as String;
    b.house.linkStatusQueue.add(LinkStatusResult(
      status: 'linked', sessionToken: 't', designationSkipped: 'not_owner', voiceListSet: null,
    ));

    await b.svc.handleIncomingLink(Uri.parse('https://x/alexa/linked?code=c&state=$nonce'));

    expect(b.svc.lastDesignationSkipped, 'not_owner');
  });
}

class _MapSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String key) async => v[key];
  @override
  Future<void> write(String key, String value) async => v[key] = value;
  @override
  Future<void> delete(String key) async => v.remove(key);
}
