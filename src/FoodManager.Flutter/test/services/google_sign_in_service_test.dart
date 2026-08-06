import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/services/google_sign_in_service.dart';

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
}
