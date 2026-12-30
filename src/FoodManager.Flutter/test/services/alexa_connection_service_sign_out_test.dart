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
import 'package:food_manager/services/voice_link_status_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Google implements GoogleAuthClient {
  _Google({this.token});
  String? token;
  bool signedOutCalled = false;
  @override
  GoogleAccount? get currentAccount => null;
  @override
  Future<GoogleAccount?> signIn() async => null;
  @override
  Future<void> signOut() async => signedOutCalled = true;
  @override
  Future<String?> idToken() async => token;
  @override
  Future<GoogleAccount?> restoreSession() async => null;
}

class _House extends HouseholdRepository {
  _House() : super();
  Object? signOutThrows;
  int signOutCalls = 0;
  String? lastToken;
  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'd');
  @override
  Future<void> signOut({bool disconnectAlexa = false, String? googleIdToken}) async {
    signOutCalls++;
    lastToken = googleIdToken;
    if (signOutThrows != null) throw signOutThrows!;
  }
}

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String k) async => v[k];
  @override
  Future<void> write(String k, String value) async => v[k] = value;
  @override
  Future<void> delete(String k) async => v.remove(k);
}

class _Cache implements VoiceLinkStatusStore {
  VoiceLinkStatus? stored;
  @override
  Future<VoiceLinkStatus?> read() async => stored;
  @override
  Future<void> write(VoiceLinkStatus s) async => stored = s;
  @override
  Future<void> clear() async => stored = null;
}

class _NullSink implements AnalyticsSink {
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

class _Rig {
  _Rig({String? idToken, String? sessionToken})
      : google = _Google(token: idToken),
        secure = _MemSecure() {
    if (sessionToken != null) secure.v['alexa_session_token'] = sessionToken;
    service = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: SessionTokenStore(store: secure),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: _NullSink(), enabled: false),
      googleSignInService: GoogleSignInService(client: google),
      voiceLinkStatusStore: cache,
      onError: (Object e, StackTrace? s, String area) => reported.add(area),
    );
  }
  final _Google google;
  final _MemSecure secure;
  final _House house = _House();
  final _Cache cache = _Cache();
  final List<String> reported = <String>[];
  late final AlexaConnectionService service;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('server accepts the sign-out: completes and clears local state', () async {
    final rig = _Rig(idToken: 'tok', sessionToken: 'sess');

    final result = await rig.service.signOut(disconnectAlexa: true, from: AnalyticsEntryPoint.settings);

    expect(result, SignOutResult.complete);
    expect(rig.house.lastToken, 'tok');
    expect(rig.google.signedOutCalled, isTrue);
    expect(rig.service.status.value!.signedIn, isFalse);
  });

  // The reported bug: a restored cache says signed-in, but there is no Google token and no session
  // token, so the server answers 401 "googleIdToken is required" and the user is stuck forever.
  test('no credentials at all: signs out locally without calling the server', () async {
    final rig = _Rig();

    final result = await rig.service.signOut(disconnectAlexa: true, from: AnalyticsEntryPoint.settings);

    expect(result, SignOutResult.serverNotNotified);
    expect(rig.house.signOutCalls, 0);
    expect(rig.google.signedOutCalled, isTrue);
    expect(rig.service.status.value!.signedIn, isFalse);
    expect(rig.service.status.value!.alexaLinked, isFalse);
  });

  test('bare sign-out with no credentials is simply complete', () async {
    final rig = _Rig();

    final result = await rig.service.signOut(disconnectAlexa: false, from: AnalyticsEntryPoint.settings);

    expect(result, SignOutResult.complete);
    expect(rig.service.status.value!.signedIn, isFalse);
  });

  test('server rejects the credential (401): still signs out locally and drops the dead session token', () async {
    final rig = _Rig(idToken: 'tok', sessionToken: 'revoked');
    rig.house.signOutThrows = HouseholdRequestException(statusCode: 401, body: 'nope');

    final result = await rig.service.signOut(disconnectAlexa: true, from: AnalyticsEntryPoint.settings);

    expect(result, SignOutResult.serverNotNotified);
    expect(rig.secure.v, isEmpty);
    expect(rig.google.signedOutCalled, isTrue);
    expect(rig.service.status.value!.signedIn, isFalse);
  });

  test('offline: still signs out locally, and does not report connectivity failures', () async {
    final rig = _Rig(idToken: 'tok');
    rig.house.signOutThrows = const SocketException('no route');

    final result = await rig.service.signOut(disconnectAlexa: false, from: AnalyticsEntryPoint.settings);

    expect(result, SignOutResult.serverNotNotified);
    expect(rig.google.signedOutCalled, isTrue);
    expect(rig.reported, isEmpty);
  });

  test('timeout is treated like offline', () async {
    final rig = _Rig(idToken: 'tok');
    rig.house.signOutThrows = TimeoutException('slow');

    expect(await rig.service.signOut(disconnectAlexa: false, from: AnalyticsEntryPoint.settings),
        SignOutResult.serverNotNotified);
  });

  test('a connection dropped mid-response is treated like offline (#149)', () async {
    final rig = _Rig(idToken: 'tok');
    rig.house.signOutThrows = const HttpException('Connection closed while receiving data');

    expect(await rig.service.signOut(disconnectAlexa: false, from: AnalyticsEntryPoint.settings),
        SignOutResult.serverNotNotified);
    expect(rig.reported, isEmpty);
  });

  test('a server error (500) still signs out locally and is reported', () async {
    final rig = _Rig(idToken: 'tok');
    rig.house.signOutThrows = HouseholdRequestException(statusCode: 500, body: 'boom');

    final result = await rig.service.signOut(disconnectAlexa: false, from: AnalyticsEntryPoint.settings);

    expect(result, SignOutResult.serverNotNotified);
    expect(rig.google.signedOutCalled, isTrue);
    expect(rig.reported, contains('alexa.sign_out'));
  });

  test('409 (still linked to Alexa) is rethrown and nothing is signed out', () async {
    final rig = _Rig(idToken: 'tok');
    rig.house.signOutThrows = HouseholdRequestException(statusCode: 409, body: 'linked');

    await expectLater(
      rig.service.signOut(disconnectAlexa: false, from: AnalyticsEntryPoint.settings),
      throwsA(isA<HouseholdRequestException>()),
    );
    expect(rig.google.signedOutCalled, isFalse);
  });
}
