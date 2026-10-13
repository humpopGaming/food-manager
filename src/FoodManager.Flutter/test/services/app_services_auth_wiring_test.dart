import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';

import '../test_support.dart';

/// A Google picker the user closes without choosing an account.
class _CancelledGoogleAuthClient implements GoogleAuthClient {
  int signInCalls = 0;
  @override
  GoogleAccount? get currentAccount => null;
  @override
  Future<GoogleAccount?> signIn() async {
    signInCalls++;
    return null;
  }

  @override
  Future<void> signOut() async {}
  @override
  Future<String?> idToken() async => null;
  @override
  Future<GoogleAccount?> restoreSession() async => null;
}

void main() {
  setUp(createTempDocumentsDir);

  test('AppServices gives AuthService its Google sign-in, so the Google option is not "unavailable"', () async {
    final _CancelledGoogleAuthClient client = _CancelledGoogleAuthClient();
    final AppServices services = AppServices(googleSignInService: GoogleSignInService(client: client));

    final AuthResult result = await services.authService.signInWithGoogle();

    expect(client.signInCalls, 1, reason: 'the Google picker must actually open');
    expect(result.failure, AuthFailure.cancelled);
  });
}
