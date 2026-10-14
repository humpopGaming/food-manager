import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/error_reporting_service.dart' show ErrorReporter;
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/services/voice_link_status_store.dart';

import '../test_support.dart';

class _FakeGoogle implements GoogleAuthClient {
  _FakeGoogle({this.account});
  GoogleAccount? account;
  bool signInSucceeds = true;
  int signInCalls = 0;

  @override
  GoogleAccount? get currentAccount => account;
  @override
  Future<GoogleAccount?> signIn() async {
    signInCalls++;
    if (!signInSucceeds) return null;
    return account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  }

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
  int failFetchStatusCode = 503;
  int fetchCalls = 0;

  final List<LinkStatusResult> linkStatusQueue = <LinkStatusResult>[];
  int linkStatusCalls = 0;
  String? lastOriginatingListId;
  bool linkStatusThrows = false;

  /// When set, `linkStatus` awaits this instead of returning immediately — lets a test hold
  /// `confirmLink()` open mid-flight (state `confirming`) to exercise `abandonFlow()` there.
  Completer<LinkStatusResult>? pendingLinkStatus;

  int designateCalls = 0;
  final List<String> designatedListIds = <String>[];
  int unlinkCalls = 0;
  bool failMutation = false;

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    fetchCalls++;
    if (failFetch) throw HouseholdRequestException(statusCode: failFetchStatusCode, body: 'down');
    return statusToReturn;
  }

  @override
  Future<LinkStatusResult> linkStatus({
    required String googleIdToken,
    String? originatingListId,
    String? originatingListName,
  }) async {
    linkStatusCalls++;
    lastOriginatingListId = originatingListId;
    if (pendingLinkStatus != null) return pendingLinkStatus!.future;
    if (linkStatusThrows) throw HouseholdRequestException(statusCode: 503, body: 'down');
    return linkStatusQueue.isEmpty ? LinkStatusResult(status: 'not_linked') : linkStatusQueue.removeAt(0);
  }

  @override
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    designateCalls++;
    designatedListIds.add(listId);
    if (failMutation) throw HouseholdRequestException(statusCode: 503, body: 'down');
    return 'h-$listId';
  }

  @override
  Future<void> unlinkVoiceList(String googleIdToken) async {
    unlinkCalls++;
    if (failMutation) throw HouseholdRequestException(statusCode: 503, body: 'down');
  }
}

class _RecordingSink implements AnalyticsSink {
  final List<String> events = <String>[];
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async => events.add(name);
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
  int count(String name) => events.where((String e) => e == name).length;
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

class _Ctx {
  _Ctx({_FakeGoogle? google})
      : google = google ?? _FakeGoogle(),
        household = _FakeHousehold(),
        sink = _RecordingSink(),
        secure = _MapSecure();

  final _FakeGoogle google;
  final _FakeHousehold household;
  final _RecordingSink sink;
  final _MapSecure secure;

  AlexaConnectionService build({VoiceLinkStatusStore? voiceLinkStatusStore, ErrorReporter? onError}) =>
      AlexaConnectionService(
        onError: onError,
        householdRepository: household,
        sessionTokenStore: SessionTokenStore(store: secure),
        analytics: AnalyticsService(
          settingsService: SettingsService(),
          sink: sink,
          enabled: true,
        ),
        googleSignInService: GoogleSignInService(client: google),
        voiceLinkStatusStore: voiceLinkStatusStore,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(createTempDocumentsDir);

  group('confirmLink', () {
    _Ctx signedIn() =>
        _Ctx(google: _FakeGoogle(account: const GoogleAccount(email: 'alice@example.com', name: 'Alice')));

    test('signed-in user: polls directly, no extra sign-in', () async {
      final ctx = signedIn();
      ctx.household
        ..statusToReturn = _linked(listId: 'h-list-1')
        ..linkStatusQueue.add(LinkStatusResult(
          status: 'linked', sessionToken: 'sess-123', voiceListSet: 'auto', voiceLinkStatus: _linked(listId: 'h-list-1'),
        ));
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'list-1');

      final bool ok = await svc.confirmLink();

      expect(ok, isTrue);
      expect(svc.flow.value.state, ConnectFlowState.succeeded);
      expect(ctx.google.signInCalls, 0, reason: 'already signed in');
      expect(ctx.secure.v['alexa_session_token'], 'sess-123');
      expect(ctx.household.lastOriginatingListId, 'list-1');
      expect(svc.status.value!.alexaLinked, isTrue);
      expect(svc.needsVoiceListPrompt, isFalse);
      expect(ctx.sink.events,
          containsAll(<String>['alexa_connect_started', 'alexa_link_confirmed', 'alexa_connect_completed']));
    });

    test('anonymous user: signs in first, then polls', () async {
      final ctx = _Ctx();
      ctx.household
        ..statusToReturn = _linked()
        ..linkStatusQueue.add(LinkStatusResult(status: 'linked', sessionToken: 's', voiceLinkStatus: _linked()));
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.settings);

      await svc.confirmLink();

      expect(ctx.google.signInCalls, 1);
      expect(svc.flow.value.state, ConnectFlowState.succeeded);
      expect(svc.needsVoiceListPrompt, isTrue);
    });

    test('sign-in failure ends in failed', () async {
      final ctx = _Ctx()..google.signInSucceeds = false;
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list);

      final bool ok = await svc.confirmLink();

      expect(ok, isFalse);
      expect(svc.flow.value.state, ConnectFlowState.failed);
      expect(ctx.sink.events, contains('alexa_connect_failed'));
    });

    test('not linked: fails without touching the session token', () async {
      final ctx = signedIn();
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list);

      final bool ok = await svc.confirmLink();

      expect(ok, isFalse);
      expect(svc.flow.value.state, ConnectFlowState.failed);
      expect(ctx.secure.sessionTokenWrites, 0);
      expect(ctx.sink.events, contains('alexa_connect_failed'));
    });

    test('network error: fails', () async {
      final ctx = signedIn()..household.linkStatusThrows = true;
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list);

      final bool ok = await svc.confirmLink();

      expect(ok, isFalse);
      expect(svc.flow.value.state, ConnectFlowState.failed);
    });

    test('a server fault while polling is reported with its status and shown as a server problem, '
        'not as "not linked"', () async {
      final List<String> reported = <String>[];
      final ctx = signedIn();
      ctx.household.linkStatusQueue.add(LinkStatusResult(status: 'error', httpStatus: 500));
      final svc = ctx.build(onError: (Object e, StackTrace? s, String context) {
        reported.add('$context: $e');
      });
      svc.beginConnect(entryPoint: ConnectEntryPoint.list);

      final bool ok = await svc.confirmLink();

      expect(ok, isFalse);
      expect(svc.flow.value.state, ConnectFlowState.failed);
      expect(svc.flow.value.failureReason, ConnectFailureReason.server);
      expect(reported, hasLength(1));
      expect(reported.single, contains('alexa.link_status'));
      expect(reported.single, contains('500'));
    });

    test('a rejected sign-in (401) while polling asks the user to sign in again and is not reported '
        'as a server fault', () async {
      final List<String> reported = <String>[];
      final ctx = signedIn();
      ctx.household.linkStatusQueue.add(LinkStatusResult(status: 'error', httpStatus: 401));
      final svc = ctx.build(onError: (Object e, StackTrace? s, String context) => reported.add(context));
      svc.beginConnect(entryPoint: ConnectEntryPoint.list);

      await svc.confirmLink();

      expect(svc.flow.value.failureReason, ConnectFailureReason.signInFailed);
      expect(reported, isEmpty);
    });

    test('pending_local: a designate failure never fails the connect itself', () async {
      final ctx = signedIn();
      ctx.household
        ..statusToReturn = _linked()
        ..linkStatusQueue.add(LinkStatusResult(
          status: 'linked', sessionToken: 's', voiceListSet: 'pending_local', voiceLinkStatus: _linked(),
        ))
        ..failMutation = true;
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'list-1');

      final bool ok = await svc.confirmLink();

      expect(ok, isTrue, reason: 'the user is linked; a failed local-list designation is not fatal');
      expect(svc.flow.value.state, ConnectFlowState.succeeded);
      expect(ctx.household.designateCalls, 1);
    });

    test('pending_local: completes designation via the seeding path', () async {
      final ctx = signedIn();
      ctx.household
        ..statusToReturn = _linked(listId: 'h-list-1')
        ..linkStatusQueue.add(LinkStatusResult(
          status: 'linked', sessionToken: 's', voiceListSet: 'pending_local', voiceLinkStatus: _linked(),
        ));
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'list-1');

      await svc.confirmLink();

      expect(ctx.household.designatedListIds, <String>['list-1']);
      expect(svc.flow.value.state, ConnectFlowState.succeeded);
    });
  });

  group('abandonFlow', () {
    test('is a no-op while idle (no journey in progress)', () async {
      final ctx = _Ctx(google: _FakeGoogle(account: const GoogleAccount(email: 'a@b.c', name: 'A')));
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list);

      await svc.abandonFlow();

      expect(svc.flow.value.state, ConnectFlowState.idle);
    });

    test('while confirming, moves the flow to failed', () async {
      final ctx = _Ctx(google: _FakeGoogle(account: const GoogleAccount(email: 'alice@example.com', name: 'Alice')));
      ctx.household.pendingLinkStatus = Completer<LinkStatusResult>();
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list);
      final Future<bool> confirming = svc.confirmLink();
      // Let confirmLink() run up to the point where it's awaiting linkStatus().
      await Future<void>.delayed(Duration.zero);
      expect(svc.flow.value.state, ConnectFlowState.confirming);

      await svc.abandonFlow();

      expect(svc.flow.value.state, ConnectFlowState.failed);
      expect(ctx.sink.events, contains('alexa_connect_abandoned'));

      // Let the still-pending confirmLink() resolve so it doesn't leak into the next test.
      ctx.household.pendingLinkStatus!.complete(LinkStatusResult(status: 'not_linked'));
      await confirming;
    });

    test('is a no-op after a success', () async {
      final ctx = _Ctx(google: _FakeGoogle(account: const GoogleAccount(email: 'alice@example.com', name: 'Alice')));
      ctx.household
        ..statusToReturn = _linked(listId: 'h')
        ..linkStatusQueue.add(LinkStatusResult(status: 'linked', sessionToken: 's', voiceLinkStatus: _linked(listId: 'h')));
      final svc = ctx.build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'list-1');
      await svc.confirmLink();

      await svc.abandonFlow();

      expect(svc.flow.value.state, ConnectFlowState.succeeded);
    });
  });

  // The "seeds from persisted cache" and "no-op once already set" cases are covered by
  // alexa_connection_service_hydrate_test.dart; only the gap it doesn't cover lives here.
  group('hydrate', () {
    test('a missing or unreadable cache leaves status null, never throws', () async {
      final ctx = _Ctx();
      final svc = ctx.build();

      await svc.hydrate();

      expect(svc.status.value, isNull);
    });
  });

  group('maybeRefresh throttling', () {
    test('skips the network call when the last refresh was recent', () async {
      final ctx = _Ctx();
      final svc = ctx.build();
      await svc.refresh();
      expect(ctx.household.fetchCalls, 1);

      await svc.maybeRefresh(minInterval: const Duration(minutes: 5));

      expect(ctx.household.fetchCalls, 1, reason: 'within minInterval — should not hit the network again');
    });

    test('refreshes when the last refresh is older than minInterval', () async {
      final ctx = _Ctx();
      final svc = ctx.build();
      await svc.refresh();
      expect(ctx.household.fetchCalls, 1);

      await svc.maybeRefresh(minInterval: Duration.zero);

      expect(ctx.household.fetchCalls, 2);
    });

    test('always refreshes when there has been no prior refresh', () async {
      final ctx = _Ctx();
      final svc = ctx.build();

      await svc.maybeRefresh(minInterval: const Duration(minutes: 5));

      expect(ctx.household.fetchCalls, 1);
    });
  });

  group('refresh / status', () {
    test('a failed refresh keeps the last-known value, marked stale', () async {
      final ctx = _Ctx();
      ctx.household.statusToReturn = _linked(listId: 'h');
      final svc = ctx.build();
      await svc.refresh();
      expect(svc.status.value!.alexaLinked, isTrue);

      ctx.household.failFetch = true;
      await svc.refresh();

      expect(svc.status.value!.alexaLinked, isTrue, reason: 'never flips to not-connected');
      expect(svc.status.value!.isStale, isTrue);
    });

    test('a 401 while signed out is the normal not-signed-in state, not an error to report', () async {
      final ctx = _Ctx(); // no Google account -> empty id token
      ctx.household
        ..failFetch = true
        ..failFetchStatusCode = 401;
      final List<String> reported = <String>[];
      final svc = ctx.build(onError: (Object e, StackTrace? s, String context) => reported.add(context));

      await svc.refresh();

      expect(reported, isEmpty);
    });

    test('a server failure, or a 401 for a signed-in user, is reported', () async {
      final ctx = _Ctx(google: _FakeGoogle(account: const GoogleAccount(email: 'alice@example.com', name: 'Alice')));
      final List<String> reported = <String>[];
      final svc = ctx.build(onError: (Object e, StackTrace? s, String context) => reported.add(context));

      ctx.household.failFetch = true;
      await svc.refresh(); // 503
      ctx.household.failFetchStatusCode = 401;
      await svc.refresh(); // token rejected despite being signed in

      expect(reported, <String>['alexa.refresh_status', 'alexa.refresh_status']);
    });

    test('markSignedOut clears the status', () async {
      final ctx = _Ctx();
      ctx.household.statusToReturn = _linked(listId: 'h');
      final svc = ctx.build();
      await svc.refresh();

      svc.markSignedOut();

      expect(svc.status.value!.alexaLinked, isFalse);
      expect(svc.status.value!.signedIn, isFalse);
    });
  });

  group('designateVoiceList / stopUsingVoiceList guards', () {
    test('throws AlexaNotSignedInException with no identity and no session token', () async {
      final ctx = _Ctx(); // anonymous
      final svc = ctx.build();

      expect(
        () => svc.designateVoiceList('list-1', from: AnalyticsEntryPoint.listDrawer),
        throwsA(isA<AlexaNotSignedInException>()),
      );
    });

    test('designate works on a stored session token alone', () async {
      final ctx = _Ctx();
      ctx.secure.v['alexa_session_token'] = 'sess';
      ctx.household.statusToReturn = _linked(listId: 'h-list-1');
      final svc = ctx.build();

      final String id = await svc.designateVoiceList('list-1', from: AnalyticsEntryPoint.settings);

      expect(id, 'h-list-1');
      expect(ctx.sink.events, contains('alexa_voice_list_changed'));
    });
  });

  group('drawerAlexaState', () {
    test('is exhaustive over the four cases', () {
      expect(drawerAlexaState(null, 'h1'), DrawerAlexaState.notConnected);
      expect(drawerAlexaState(_linked(), 'h1'), DrawerAlexaState.noListChosen);
      expect(drawerAlexaState(_linked(listId: 'h1'), 'h1'), DrawerAlexaState.thisList);
      expect(drawerAlexaState(_linked(listId: 'h2'), 'h1'), DrawerAlexaState.otherList);
    });
  });
}
