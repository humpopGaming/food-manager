import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/services/signed_in_account_store.dart';

import '../test_support.dart';

/// Spec 030 (T032): the Alexa connection is checked by account, so a user who signed in with any
/// method (not just Google) can connect. Existing Google behaviour is covered by
/// `alexa_connection_service_test.dart`, unchanged.

class _FakeGoogle implements GoogleAuthClient {
  _FakeGoogle();
  GoogleAccount? account;
  int signInCalls = 0;
  @override
  GoogleAccount? get currentAccount => account;
  @override
  Future<GoogleAccount?> signIn() async {
    signInCalls++;
    return account = const GoogleAccount(email: 'g@example.com', name: 'G');
  }

  @override
  Future<void> signOut() async => account = null;
  @override
  Future<String?> idToken() async => account == null ? null : 'google-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => account;
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold() : super();

  VoiceLinkStatus status = VoiceLinkStatus(
      email: 'z@example.com', name: '', designatedHouseholdId: null, designatedListName: null, alexaLinked: false, signedIn: true);
  Object? fetchError;
  int fetchCalls = 0;
  int byAccountCalls = 0;
  int byGoogleCalls = 0;
  Object? byAccountError;
  final List<LinkStatusResult> byAccountQueue = <LinkStatusResult>[];
  String? lastOriginatingListId;

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    fetchCalls++;
    final Object? error = fetchError;
    if (error != null) throw error;
    return status;
  }

  @override
  Future<LinkStatusResult> linkStatusByAccount({String? originatingListId, String? originatingListName}) async {
    byAccountCalls++;
    lastOriginatingListId = originatingListId;
    final Object? error = byAccountError;
    if (error != null) throw error;
    return byAccountQueue.isEmpty ? LinkStatusResult(status: 'not_linked') : byAccountQueue.removeAt(0);
  }

  @override
  Future<LinkStatusResult> linkStatus({
    required String googleIdToken,
    String? originatingListId,
    String? originatingListName,
  }) async {
    byGoogleCalls++;
    return LinkStatusResult(status: 'not_linked');
  }
}

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  int tokenWrites = 0;
  @override
  Future<String?> read(String key) async => v[key];
  @override
  Future<void> write(String key, String value) async {
    if (key == 'alexa_session_token') tokenWrites++;
    v[key] = value;
  }

  @override
  Future<void> delete(String key) async => v.remove(key);
}

class _Sink implements AnalyticsSink {
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

class _NoopAuthApi extends AuthApi {
  _NoopAuthApi() : super(baseUrl: 'http://127.0.0.1:1');
}

/// A timer the test fires by hand, recording the delay it was asked for.
class _ManualTimer implements Timer {
  _ManualTimer(this.delay, this.callback);
  final Duration delay;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;

  void fire() {
    fired = true;
    callback();
  }

  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled && !fired;
  @override
  int get tick => fired ? 1 : 0;
}

VoiceLinkStatus _linkedStatus() => VoiceLinkStatus(
    email: 'z@example.com', name: '', designatedHouseholdId: null, designatedListName: null, alexaLinked: true, signedIn: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeHousehold household;
  late _MemSecure secure;
  late _FakeGoogle google;
  late List<String> reports;
  late List<_ManualTimer> timers;

  setUp(() async {
    await createTempDocumentsDir();
    household = _FakeHousehold();
    secure = _MemSecure();
    google = _FakeGoogle();
    reports = <String>[];
    timers = <_ManualTimer>[];
  });

  AlexaConnectionService build({bool withAuth = true}) => AlexaConnectionService(
        householdRepository: household,
        sessionTokenStore: SessionTokenStore(store: secure),
        analytics: AnalyticsService(settingsService: SettingsService(), sink: _Sink(), enabled: true),
        googleSignInService: GoogleSignInService(client: google, markerStore: _MemSecure()..v['google_explicit_sign_in'] = '1'),
        authService: withAuth
            ? AuthService(
                api: _NoopAuthApi(),
                sessionTokenStore: SessionTokenStore(store: secure),
                accountStore: SignedInAccountStore(),
                deviceId: () async => 'device-1')
            : null,
        onError: (Object e, StackTrace? s, String context) => reports.add('$context:${e.runtimeType}'),
        retryTimer: (Duration d, void Function() cb) {
          final _ManualTimer t = _ManualTimer(d, cb);
          timers.add(t);
          return t;
        },
      );

  group('confirmLink with a session token', () {
    test('polls by account: no Google sign-in, no Google poll, no new token stored', () async {
      secure.v['alexa_session_token'] = 'existing-token';
      household.byAccountQueue.add(LinkStatusResult(status: 'linked', voiceListSet: 'auto', voiceLinkStatus: _linkedStatus()));
      household.status = _linkedStatus();
      final AlexaConnectionService svc = build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'list-1');

      final bool ok = await svc.confirmLink();

      expect(ok, isTrue);
      expect(svc.flow.value.state, ConnectFlowState.succeeded);
      expect(household.byAccountCalls, 1);
      expect(household.lastOriginatingListId, 'list-1');
      expect(household.byGoogleCalls, 0);
      expect(google.signInCalls, 0);
      expect(secure.tokenWrites, 0);
      expect(svc.status.value!.alexaLinked, isTrue);
    });

    test('not linked yet goes to troubleshooting (failed / notLinked)', () async {
      secure.v['alexa_session_token'] = 'existing-token';
      final AlexaConnectionService svc = build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.settings);

      final bool ok = await svc.confirmLink();

      expect(ok, isFalse);
      expect(svc.flow.value.state, ConnectFlowState.failed);
      expect(svc.flow.value.failureReason, ConnectFailureReason.notLinked);
    });

    test('not linked but previously linked fails as relinkInAlexa: Alexa still holds the old link', () async {
      secure.v['alexa_session_token'] = 'existing-token';
      household.byAccountQueue.add(LinkStatusResult(status: 'not_linked', alexaPreviouslyLinked: true));
      final AlexaConnectionService svc = build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.settings);

      final bool ok = await svc.confirmLink();

      expect(ok, isFalse);
      expect(svc.flow.value.state, ConnectFlowState.failed);
      expect(svc.flow.value.failureReason, ConnectFailureReason.relinkInAlexa);
    });

    test('a user-initiated failure with no connection lands in troubleshooting as a network failure, not silently', () async {
      secure.v['alexa_session_token'] = 'existing-token';
      household.byAccountError = const SocketException('offline');
      final AlexaConnectionService svc = build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.settings);

      final bool ok = await svc.confirmLink();

      expect(ok, isFalse);
      expect(svc.flow.value.state, ConnectFlowState.failed);
      expect(svc.flow.value.failureReason, ConnectFailureReason.network);
      expect(reports, isEmpty, reason: 'connectivity failures are never reported');
      expect(timers, isEmpty, reason: 'a user-initiated check is not retried in the background');
    });
  });

  group('a connection dropped mid-response (#149)', () {
    test('is a network failure on a user-initiated check, and is not reported', () async {
      secure.v['alexa_session_token'] = 'existing-token';
      household.byAccountError = const HttpException('Connection closed while receiving data');
      final AlexaConnectionService svc = build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.settings);

      expect(await svc.confirmLink(), isFalse);

      expect(svc.flow.value.failureReason, ConnectFailureReason.network);
      expect(reports, isEmpty);
    });

    test('says the server cannot be reached, not the generic message', () {
      expect(friendlyAlexaError(const HttpException('closed')),
          "Can't reach the Food Manager server. Check your connection and try again.");
    });
  });

  group('confirmLink while signed out', () {
    test('with a sign-in service and no credential, it does not sign in with Google behind the scenes', () async {
      final AlexaConnectionService svc = build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.settings);

      final bool ok = await svc.confirmLink();

      expect(ok, isFalse);
      expect(svc.flow.value.failureReason, ConnectFailureReason.signInFailed);
      expect(google.signInCalls, 0);
      expect(household.byAccountCalls, 0);
    });

    test('an existing Google user without a token yet still polls by Google identity', () async {
      google.account = const GoogleAccount(email: 'old@example.com', name: 'Old');
      final AlexaConnectionService svc = build();
      svc.beginConnect(entryPoint: ConnectEntryPoint.settings);

      await svc.confirmLink();

      expect(household.byGoogleCalls, 1);
      expect(household.byAccountCalls, 0);
    });

    test('hasCredential is true with a session token or a Google identity, false otherwise', () async {
      expect(await build().hasCredential(), isFalse);

      secure.v['alexa_session_token'] = 't';
      expect(await build().hasCredential(), isTrue);

      secure.v.clear();
      google.account = const GoogleAccount(email: 'g@example.com', name: 'G');
      expect(await build().hasCredential(), isTrue);
    });
  });

  group('background refresh with no connection', () {
    test('is silent, keeps the last-known state as stale, and retries with backoff 5 s then 10 s to 5 min', () async {
      secure.v['alexa_session_token'] = 't';
      household.status = _linkedStatus();
      final AlexaConnectionService svc = build();
      await svc.refresh();
      expect(svc.status.value!.isStale, isFalse);
      household.fetchError = const SocketException('offline');

      await svc.refresh();

      expect(reports, isEmpty);
      expect(svc.status.value!.alexaLinked, isTrue, reason: 'never flips to "not connected" on a network failure');
      expect(svc.status.value!.isStale, isTrue);
      expect(timers.map((_ManualTimer t) => t.delay), <Duration>[const Duration(seconds: 5)]);

      final List<Duration> expected = <Duration>[
        const Duration(seconds: 5),
        const Duration(seconds: 10),
        const Duration(seconds: 20),
        const Duration(seconds: 40),
        const Duration(seconds: 80),
        const Duration(seconds: 160),
        const Duration(minutes: 5),
        const Duration(minutes: 5),
      ];
      for (int i = 0; i < expected.length - 1; i++) {
        timers.last.fire();
        await Future<void>.delayed(Duration.zero);
      }
      expect(timers.map((_ManualTimer t) => t.delay).toList(), expected);
      expect(reports, isEmpty);
    });

    test('a connection dropped mid-response takes the same quiet retry path (#149)', () async {
      secure.v['alexa_session_token'] = 't';
      household.status = _linkedStatus();
      final AlexaConnectionService svc = build();
      await svc.refresh();
      household.fetchError = const HttpException('Connection closed while receiving data');

      await svc.refresh();

      expect(reports, isEmpty);
      expect(svc.status.value!.alexaLinked, isTrue);
      expect(svc.status.value!.isStale, isTrue);
      expect(timers.map((_ManualTimer t) => t.delay), <Duration>[const Duration(seconds: 5)]);
    });

    test('a retry that succeeds clears the stale flag and stops retrying; backoff restarts at 5 s next time', () async {
      secure.v['alexa_session_token'] = 't';
      household.status = _linkedStatus();
      final AlexaConnectionService svc = build();
      household.fetchError = const SocketException('offline');
      await svc.refresh();
      expect(timers, hasLength(1));

      household.fetchError = null;
      timers.single.fire();
      await Future<void>.delayed(Duration.zero);

      expect(svc.status.value!.isStale, isFalse);
      expect(timers, hasLength(1), reason: 'no further retry after success');

      household.fetchError = TimeoutException('slow');
      await svc.refresh();
      expect(timers.last.delay, const Duration(seconds: 5));
    });

    test('only one retry is ever pending, and dispose cancels it', () async {
      secure.v['alexa_session_token'] = 't';
      final AlexaConnectionService svc = build();
      household.fetchError = const SocketException('offline');

      await svc.refresh();
      await svc.refresh();

      expect(timers.where((_ManualTimer t) => t.isActive), hasLength(1));
      svc.dispose();
      expect(timers.every((_ManualTimer t) => !t.isActive), isTrue);
    });

    test('a server error (not connectivity) is reported and is not retried in the background', () async {
      secure.v['alexa_session_token'] = 't';
      household.fetchError = HouseholdRequestException(statusCode: 503, body: 'down');
      final AlexaConnectionService svc = build();

      await svc.refresh();

      expect(reports, <String>['alexa.refresh_status:HouseholdRequestException']);
      expect(timers, isEmpty);
    });
  });
}
