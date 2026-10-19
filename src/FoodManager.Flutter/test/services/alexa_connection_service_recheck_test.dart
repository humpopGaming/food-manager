import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';

import '../test_support.dart';

/// Spec 031 (T009): the help page re-checks the Alexa link in the background. The check must be
/// invisible until it finds the link, and must never prompt, spin, report connectivity trouble or
/// run twice at once.

class _FakeGoogle implements GoogleAuthClient {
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
      email: 'z@example.com',
      name: '',
      designatedHouseholdId: null,
      designatedListName: null,
      alexaLinked: false,
      signedIn: true);
  int byAccountCalls = 0;
  int byGoogleCalls = 0;
  Object? byAccountError;
  Completer<LinkStatusResult>? gate;
  final List<LinkStatusResult> byAccountQueue = <LinkStatusResult>[];
  LinkStatusResult byGoogleResult = LinkStatusResult(status: 'not_linked');
  String? lastOriginatingListId;

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => status;

  @override
  Future<LinkStatusResult> linkStatusByAccount({String? originatingListId, String? originatingListName}) async {
    byAccountCalls++;
    lastOriginatingListId = originatingListId;
    if (gate != null) return gate!.future;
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
    return byGoogleResult;
  }
}

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String key) async => v[key];
  @override
  Future<void> write(String key, String value) async => v[key] = value;
  @override
  Future<void> delete(String key) async => v.remove(key);
}

class _RecordingSink implements AnalyticsSink {
  final List<String> events = <String>[];
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async => events.add(name);
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

VoiceLinkStatus _linkedStatus() => VoiceLinkStatus(
    email: 'z@example.com',
    name: '',
    designatedHouseholdId: null,
    designatedListName: null,
    alexaLinked: true,
    signedIn: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeHousehold household;
  late _MemSecure secure;
  late _FakeGoogle google;
  late _RecordingSink sink;
  late List<String> reports;

  setUp(() async {
    await createTempDocumentsDir();
    household = _FakeHousehold();
    secure = _MemSecure()..v['alexa_session_token'] = 'existing-token';
    google = _FakeGoogle();
    sink = _RecordingSink();
    reports = <String>[];
  });

  AlexaConnectionService build() => AlexaConnectionService(
        householdRepository: household,
        sessionTokenStore: SessionTokenStore(store: secure),
        analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
        googleSignInService: GoogleSignInService(client: google, markerStore: _MemSecure()..v['google_explicit_sign_in'] = '1'),
        onError: (Object e, StackTrace? s, String context) => reports.add('$context:${e.runtimeType}'),
        retryTimer: (Duration d, void Function() cb) => Timer(const Duration(days: 1), cb),
      );

  /// A service whose visible check already failed, as when the help page opens.
  Future<AlexaConnectionService> failed({LinkStatusResult? first}) async {
    if (first != null) household.byAccountQueue.add(first);
    final AlexaConnectionService svc = build()
      ..beginConnect(entryPoint: ConnectEntryPoint.settings, originatingListId: 'list-1');
    await svc.confirmLink();
    expect(svc.flow.value.state, ConnectFlowState.failed);
    sink.events.clear();
    household.byAccountCalls = 0;
    return svc;
  }

  test('finding the link runs the normal success path and lands in succeeded', () async {
    final AlexaConnectionService svc = await failed();
    household.byAccountQueue.add(LinkStatusResult(status: 'linked', voiceListSet: 'auto', voiceLinkStatus: _linkedStatus()));
    household.status = _linkedStatus();

    final bool linked = await svc.recheckQuietly();

    expect(linked, isTrue);
    expect(svc.flow.value.state, ConnectFlowState.succeeded);
    expect(svc.status.value!.alexaLinked, isTrue);
    expect(household.lastOriginatingListId, 'list-1', reason: 'same originating list as the visible check');
    expect(sink.events.where((String e) => e == 'alexa_connect_completed'), hasLength(1));
    expect(sink.events, isNot(contains('alexa_connect_started')), reason: 'a quiet check is not a new attempt');
    expect(reports, isEmpty);
  });

  test('not linked, previously linked, 401 and server errors change nothing the user can see', () async {
    final AlexaConnectionService svc = await failed(first: LinkStatusResult(status: 'not_linked', alexaPreviouslyLinked: true));
    final ConnectFlowStatus before = svc.flow.value;
    final List<ConnectFlowStatus> seen = <ConnectFlowStatus>[];
    svc.flow.addListener(() => seen.add(svc.flow.value));

    for (final LinkStatusResult r in <LinkStatusResult>[
      LinkStatusResult(status: 'not_linked'),
      LinkStatusResult(status: 'not_linked', alexaPreviouslyLinked: true),
      LinkStatusResult(status: 'error', httpStatus: 401),
      LinkStatusResult(status: 'error', httpStatus: 500),
    ]) {
      household.byAccountQueue.add(r);
      expect(await svc.recheckQuietly(), isFalse);
    }

    expect(svc.flow.value, before);
    expect(seen, isEmpty, reason: 'no listener is woken, so no spinner or message');
    expect(sink.events, isEmpty);
  });

  test('a server error is reported, a 401 and not-linked are not', () async {
    final AlexaConnectionService svc = await failed();
    household.byAccountQueue.addAll(<LinkStatusResult>[
      LinkStatusResult(status: 'not_linked'),
      LinkStatusResult(status: 'error', httpStatus: 401),
    ]);
    await svc.recheckQuietly();
    await svc.recheckQuietly();
    expect(reports, isEmpty);

    household.byAccountQueue.add(LinkStatusResult(status: 'error', httpStatus: 500));
    await svc.recheckQuietly();
    expect(reports, <String>['alexa.link_status:HouseholdRequestException']);
  });

  test('a connectivity failure is swallowed: not reported, state untouched', () async {
    final AlexaConnectionService svc = await failed();
    final ConnectFlowStatus before = svc.flow.value;

    for (final Object error in <Object>[
      const SocketException('offline'),
      TimeoutException('slow'),
      const HandshakeException('tls'),
    ]) {
      household.byAccountError = error;
      expect(await svc.recheckQuietly(), isFalse);
    }

    expect(reports, isEmpty);
    expect(svc.flow.value, before);
  });

  test('any other exception is reported once, still without touching the state', () async {
    final AlexaConnectionService svc = await failed();
    household.byAccountError = StateError('boom');

    expect(await svc.recheckQuietly(), isFalse);

    expect(reports, <String>['alexa.recheck:StateError']);
    expect(svc.flow.value.state, ConnectFlowState.failed);
  });

  test('with no session token and no Google identity it does nothing and never prompts for sign-in', () async {
    final AlexaConnectionService svc = await failed();
    secure.v.clear();
    household.byAccountCalls = 0;

    expect(await svc.recheckQuietly(), isFalse);

    expect(household.byAccountCalls, 0);
    expect(household.byGoogleCalls, 0);
    expect(google.signInCalls, 0);
  });

  test('an existing Google user without a token yet is checked by Google identity, without signing in', () async {
    secure.v.clear();
    google.account = const GoogleAccount(email: 'old@example.com', name: 'Old');
    final AlexaConnectionService svc = build()..beginConnect(entryPoint: ConnectEntryPoint.settings);
    await svc.confirmLink();
    household.byGoogleCalls = 0;
    google.signInCalls = 0;
    household.byGoogleResult = LinkStatusResult(status: 'linked', sessionToken: 'tok', voiceLinkStatus: _linkedStatus());
    household.status = _linkedStatus();

    expect(await svc.recheckQuietly(), isTrue);

    expect(household.byGoogleCalls, 1);
    expect(google.signInCalls, 0);
    expect(secure.v['alexa_session_token'], 'tok');
  });

  test('never runs two checks at once', () async {
    final AlexaConnectionService svc = await failed();
    household.gate = Completer<LinkStatusResult>();

    final Future<bool> first = svc.recheckQuietly();
    await Future<void>.delayed(Duration.zero);
    final bool second = await svc.recheckQuietly();

    expect(second, isFalse);
    expect(household.byAccountCalls, 1);
    household.gate!.complete(LinkStatusResult(status: 'not_linked'));
    expect(await first, isFalse);

    household.gate = null;
    expect(await svc.recheckQuietly(), isFalse);
    expect(household.byAccountCalls, 2, reason: 'free to run again once the first has finished');
  });

  test('does nothing while the user\'s own check is running', () async {
    final AlexaConnectionService svc = build()..beginConnect(entryPoint: ConnectEntryPoint.settings);
    household.gate = Completer<LinkStatusResult>();
    final Future<bool> visible = svc.confirmLink();
    await Future<void>.delayed(Duration.zero);
    expect(svc.flow.value.state, ConnectFlowState.confirming);
    household.byAccountCalls = 0;

    expect(await svc.recheckQuietly(), isFalse);

    expect(household.byAccountCalls, 0);
    household.gate!.complete(LinkStatusResult(status: 'not_linked'));
    await visible;
  });
}
