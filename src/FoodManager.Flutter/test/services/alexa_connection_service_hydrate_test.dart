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

class _FakeGoogle implements GoogleAuthClient {
  GoogleAccount? account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  GoogleAccount? get currentAccount => account;
  @override
  Future<GoogleAccount?> signIn() async => account;
  @override
  Future<void> signOut() async => account = null;
  @override
  Future<String?> idToken() async => account == null ? null : 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => account;
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold() : super();
  VoiceLinkStatus toReturn = VoiceLinkStatus(
    email: 'fresh@example.com', name: 'Fresh', designatedHouseholdId: 'h-fresh',
    designatedListName: 'Fresh List', alexaLinked: true, signedIn: true,
  );
  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => toReturn;
}

class _FakeStore implements VoiceLinkStatusStore {
  VoiceLinkStatus? stored;
  final List<VoiceLinkStatus> writes = <VoiceLinkStatus>[];
  @override
  Future<VoiceLinkStatus?> read() async => stored;
  @override
  Future<void> write(VoiceLinkStatus s) async {
    writes.add(s);
    stored = s;
  }
  @override
  Future<void> clear() async => stored = null;
}

AlexaConnectionService _build(_FakeHousehold house, _FakeStore store, {_FakeGoogle? google}) =>
    AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: SessionTokenStore(store: _MemSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: _NullSink(), enabled: false),
      googleSignInService: GoogleSignInService(client: google ?? _FakeGoogle()),
      voiceLinkStatusStore: store,
    );

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String k) async => v[k];
  @override
  Future<void> write(String k, String value) async => v[k] = value;
  @override
  Future<void> delete(String k) async => v.remove(k);
}

class _NullSink implements AnalyticsSink {
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('hydrate() seeds status from the persisted value, flagged stale', () async {
    final store = _FakeStore()
      ..stored = VoiceLinkStatus(
        email: 'cached@example.com', name: 'Cached', designatedHouseholdId: 'h-cached',
        designatedListName: 'Cached List', alexaLinked: true, signedIn: true,
      );
    final svc = _build(_FakeHousehold(), store);

    await svc.hydrate();

    expect(svc.status.value, isNotNull);
    expect(svc.status.value!.email, 'cached@example.com');
    expect(svc.status.value!.alexaLinked, isTrue);
    expect(svc.status.value!.isStale, isTrue);
  });

  test('hydrate() is a no-op once status is already set', () async {
    final store = _FakeStore()
      ..stored = VoiceLinkStatus(
        email: 'cached@example.com', name: 'Cached', designatedHouseholdId: null,
        designatedListName: null, alexaLinked: true, signedIn: true,
      );
    final house = _FakeHousehold();
    final svc = _build(house, store);

    await svc.refresh(); // sets status.value from the live fetch
    expect(svc.status.value!.email, 'fresh@example.com');

    await svc.hydrate();
    expect(svc.status.value!.email, 'fresh@example.com'); // unchanged
  });

  test('a successful refresh writes the fresh status through to the cache (not stale)', () async {
    final store = _FakeStore();
    final svc = _build(_FakeHousehold(), store);

    await svc.refresh();
    await _tick();

    expect(store.writes, isNotEmpty);
    expect(store.writes.last.email, 'fresh@example.com');
    expect(store.writes.last.isStale, isFalse);
  });

  test('markSignedOut() persists the cleared status so it survives a relaunch', () async {
    final store = _FakeStore()
      ..stored = VoiceLinkStatus(
        email: 'cached@example.com', name: 'Cached', designatedHouseholdId: 'h',
        designatedListName: 'L', alexaLinked: true, signedIn: true,
      );
    final svc = _build(_FakeHousehold(), store);

    svc.markSignedOut();
    await _tick();

    expect(store.stored, isNotNull);
    expect(store.stored!.alexaLinked, isFalse);
    expect(store.stored!.signedIn, isFalse);
  });
}
