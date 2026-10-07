import 'package:google_sign_in/google_sign_in.dart' as gsi;

import '../models/google_account.dart';
import 'api_config.dart';
import 'session_token_store.dart';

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
    // On Android `google_sign_in` has no way to refresh an ID token through
    // `account.authentication` alone — it re-uses the token minted at the last
    // interactive login (see the plugin's `response.idToken ??= _idToken`), which
    // expires after ~1h and is then rejected by the server with a 401 ("Google
    // sign-in was not accepted"). `signInSilently(reAuthenticate: true)` forces
    // the platform to mint a fresh ID token. Falls back to `currentUser` (a
    // possibly-stale token, but better than none) when the silent refresh can't
    // complete — e.g. offline — so callers still degrade gracefully.
    gsi.GoogleSignInAccount? account =
        await _googleSignIn.signInSilently(reAuthenticate: true);
    account ??= _googleSignIn.currentUser;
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
///
/// Google's silent sign-in succeeds for any account on the device that ever granted this app
/// consent — including on a brand-new install. So the app only trusts it once *this install* has
/// seen an explicit [signIn]: that is recorded in [markerStore] (Keystore-backed, so it is not
/// restored by Android Auto Backup). Without a marker, [restoreSession] and [idToken] return null
/// and never touch the plugin. [markerStore] defaults to the real Keystore only when no [client]
/// is injected; tests that inject a client opt in by passing a store.
class GoogleSignInService {
  GoogleSignInService({GoogleAuthClient? client, SecureKeyValueStore? markerStore})
      : _client = client ?? _RealGoogleAuthClient(),
        _marker = markerStore ?? (client == null ? platformSecureStore : null);

  static const String _markerKey = 'google_explicit_sign_in';

  final GoogleAuthClient _client;
  final SecureKeyValueStore? _marker;

  GoogleAccount? get currentAccount => _client.currentAccount;

  Future<GoogleAccount?> signIn() async {
    final GoogleAccount? account = await _client.signIn();
    if (account != null) await _marker?.write(_markerKey, '1');
    return account;
  }

  Future<void> signOut() async {
    try {
      await _client.signOut();
    } finally {
      await _marker?.delete(_markerKey);
    }
  }

  Future<String?> idToken() async => await _hasExplicitSignIn() ? _client.idToken() : null;

  Future<GoogleAccount?> restoreSession() async =>
      await _hasExplicitSignIn() ? _client.restoreSession() : null;

  Future<bool> _hasExplicitSignIn() async {
    final SecureKeyValueStore? marker = _marker;
    if (marker == null) return true;
    try {
      return await marker.read(_markerKey) != null;
    } catch (_) {
      return false; // unreadable secure storage: treat as signed out rather than guess
    }
  }
}
