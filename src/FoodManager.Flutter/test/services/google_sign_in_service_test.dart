import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/services/google_sign_in_service.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  GoogleAccount? _current;
  String? tokenToReturn = 'fake-id-token';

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
}
