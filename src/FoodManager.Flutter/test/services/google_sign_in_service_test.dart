import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/session_token_store.dart';

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String k) async => v[k];
  @override
  Future<void> write(String k, String value) async => v[k] = value;
  @override
  Future<void> delete(String k) async => v.remove(k);
}

/// Counts calls so a test can prove the plugin was never asked to sign in silently.
class _CountingClient extends _FakeGoogleAuthClient {
  int restoreCalls = 0;
  int idTokenCalls = 0;
  @override
  Future<GoogleAccount?> restoreSession() {
    restoreCalls++;
    return super.restoreSession();
  }

  @override
  Future<String?> idToken() {
    idTokenCalls++;
    return super.idToken();
  }
}

class _CancellingClient extends _FakeGoogleAuthClient {
  @override
  Future<GoogleAccount?> signIn() async => null;
}

class _FakeGoogleAuthClient implements GoogleAuthClient {
  GoogleAccount? _current;
  String? tokenToReturn = 'fake-id-token';

  /// What a previously-granted session (outside this process) would restore
  /// to, e.g. the native Google Sign-In plugin's own remembered account —
  /// independent of [_current], which only tracks an explicit [signIn] made
  /// during this fake's lifetime.
  GoogleAccount? sessionToRestore;

  @override
  GoogleAccount? get currentAccount => _current;

  @override
  Future<GoogleAccount?> signIn() async {
    _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
    return _current;
  }

  @override
  Future<void> signOut() async {
    _current = null;
  }

  @override
  Future<String?> idToken() async => tokenToReturn;

  @override
  Future<GoogleAccount?> restoreSession() async {
    _current = sessionToRestore;
    return _current;
  }
}

void main() {
  test('currentAccount is null before signing in', () {
    final service = GoogleSignInService(client: _FakeGoogleAuthClient());

    expect(service.currentAccount, isNull);
  });

  test('signIn() sets currentAccount and returns it', () async {
    final client = _FakeGoogleAuthClient();
    final service = GoogleSignInService(client: client);

    final account = await service.signIn();

    expect(account, isNotNull);
    expect(account!.email, 'alice@example.com');
    expect(service.currentAccount, isNotNull);
  });

  test('signOut() clears currentAccount', () async {
    final client = _FakeGoogleAuthClient();
    final service = GoogleSignInService(client: client);
    await service.signIn();

    await service.signOut();

    expect(service.currentAccount, isNull);
  });

  test('idToken() returns a fresh token on demand', () async {
    final client = _FakeGoogleAuthClient()..tokenToReturn = 'a-fresh-token';
    final service = GoogleSignInService(client: client);

    final token = await service.idToken();

    expect(token, 'a-fresh-token');
  });

  test('restoreSession() rehydrates currentAccount from a previous session, without signIn() being called', () async {
    final client = _FakeGoogleAuthClient()
      ..sessionToRestore = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
    final service = GoogleSignInService(client: client);

    expect(service.currentAccount, isNull, reason: 'nothing has signed in yet in this process');

    final account = await service.restoreSession();

    expect(account, isNotNull);
    expect(account!.email, 'alice@example.com');
    expect(service.currentAccount, isNotNull, reason: 'restoreSession() must update currentAccount as a side effect');
  });

  test('restoreSession() leaves currentAccount null when there is no previous session', () async {
    final service = GoogleSignInService(client: _FakeGoogleAuthClient());

    final account = await service.restoreSession();

    expect(account, isNull);
    expect(service.currentAccount, isNull);
  });

  // A Play install on a device whose Google account already granted this app consent, or an Auto
  // Backup restore, must not read as "signed in" — only an explicit in-app sign-in counts.
  group('explicit sign-in marker', () {
    const GoogleAccount remembered = GoogleAccount(email: 'alice@example.com', name: 'Alice');

    test('restoreSession() does not sign in silently on a fresh install', () async {
      final client = _CountingClient()..sessionToRestore = remembered;
      final service = GoogleSignInService(client: client, markerStore: _MemSecure());

      expect(await service.restoreSession(), isNull);
      expect(client.restoreCalls, 0);
      expect(service.currentAccount, isNull);
    });

    test('idToken() yields null without asking the plugin when never explicitly signed in', () async {
      final client = _CountingClient();
      final service = GoogleSignInService(client: client, markerStore: _MemSecure());

      expect(await service.idToken(), isNull);
      expect(client.idTokenCalls, 0);
    });

    test('after an explicit signIn(), restoreSession() works on the next launch', () async {
      final marker = _MemSecure();
      await GoogleSignInService(client: _CountingClient(), markerStore: marker).signIn();

      final relaunchClient = _CountingClient()..sessionToRestore = remembered;
      final relaunched = GoogleSignInService(client: relaunchClient, markerStore: marker);

      expect(await relaunched.restoreSession(), isNotNull);
      expect(await relaunched.idToken(), 'fake-id-token');
    });

    test('signOut() clears the marker so the next launch starts signed out', () async {
      final marker = _MemSecure();
      final first = GoogleSignInService(client: _CountingClient(), markerStore: marker);
      await first.signIn();
      await first.signOut();

      final relaunchClient = _CountingClient()..sessionToRestore = remembered;
      final relaunched = GoogleSignInService(client: relaunchClient, markerStore: marker);

      expect(await relaunched.restoreSession(), isNull);
      expect(relaunchClient.restoreCalls, 0);
    });

    test('a cancelled signIn() does not set the marker', () async {
      final marker = _MemSecure();
      final service = GoogleSignInService(client: _CancellingClient(), markerStore: marker);

      expect(await service.signIn(), isNull);
      expect(marker.v, isEmpty);
    });
  });
}
