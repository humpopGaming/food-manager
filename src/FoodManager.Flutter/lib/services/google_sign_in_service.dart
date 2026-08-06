import 'package:google_sign_in/google_sign_in.dart' as gsi;

import '../models/google_account.dart';
import 'api_config.dart';

/// Seam between [GoogleSignInService] and the real `google_sign_in` plugin,
/// so tests can inject a fake instead of driving real platform channels
/// (mirrors the server-side `GoogleIdentityService`'s injectable-delegate
/// pattern, research.md §1/§2).
abstract class GoogleAuthClient {
  GoogleAccount? get currentAccount;
  Future<GoogleAccount?> signIn();
  Future<void> signOut();

  /// A fresh ID token for the currently signed-in account, or null if
  /// nobody is signed in.
  Future<String?> idToken();

  /// Rehydrates [currentAccount] from a previously-granted Google session
  /// without prompting the user, or returns null if there isn't one. Must be
  /// called on app startup — [currentAccount] otherwise only reflects an
  /// explicit [signIn] made earlier in the *same* process, so it reads as
  /// signed-out after every cold start even when Google still remembers the
  /// user.
  Future<GoogleAccount?> restoreSession();
}

class _RealGoogleAuthClient implements GoogleAuthClient {
  _RealGoogleAuthClient()
      : _googleSignIn = gsi.GoogleSignIn(
          scopes: const <String>['email', 'profile'],
          serverClientId: googleWebClientId,
        );

  final gsi.GoogleSignIn _googleSignIn;

  @override
  GoogleAccount? get currentAccount => _toAccount(_googleSignIn.currentUser);

  @override
  Future<GoogleAccount?> signIn() async => _toAccount(await _googleSignIn.signIn());

  @override
  Future<void> signOut() async {
    await _googleSignIn.signOut();
  }

  @override
  Future<String?> idToken() async {
    final gsi.GoogleSignInAccount? account = _googleSignIn.currentUser ?? await _googleSignIn.signInSilently();
    if (account == null) return null;
    final gsi.GoogleSignInAuthentication auth = await account.authentication;
    return auth.idToken;
  }

  @override
  Future<GoogleAccount?> restoreSession() async => _toAccount(await _googleSignIn.signInSilently());

  GoogleAccount? _toAccount(gsi.GoogleSignInAccount? account) =>
      account == null ? null : GoogleAccount(email: account.email, name: account.displayName ?? account.email);
}

/// Thin wrapper the rest of the app depends on for Google sign-in (spec 007,
/// FR-001). Sits in `lib/services` per constitution Principle II — pages
/// bind only.
class GoogleSignInService {
  GoogleSignInService({GoogleAuthClient? client}) : _client = client ?? _RealGoogleAuthClient();

  final GoogleAuthClient _client;

  GoogleAccount? get currentAccount => _client.currentAccount;

  Future<GoogleAccount?> signIn() => _client.signIn();

  Future<void> signOut() => _client.signOut();

  Future<String?> idToken() => _client.idToken();

  Future<GoogleAccount?> restoreSession() => _client.restoreSession();
}
