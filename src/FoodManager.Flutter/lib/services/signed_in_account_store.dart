import '../models/signed_in_account.dart';
import 'json_store.dart';

/// Persists the last-known [SignedInAccount] so Settings can show "Signed in as ..." and the
/// Linked sign-in methods list immediately, including offline. Non-sensitive by design (an address
/// and provider names); the session token lives only in `SessionTokenStore`'s secure storage.
class SignedInAccountStore {
  SignedInAccountStore({JsonStore? store})
      : _store = store ??
            JsonStore(
              fileName: 'signed_in_account.json',
              seedAssetPath: 'assets/data/signed_in_account.json',
            );

  static const String _key = 'account';

  final JsonStore _store;

  Future<SignedInAccount?> read() async {
    final Map<String, dynamic> doc = await _store.read();
    final Object? raw = doc[_key];
    if (raw is! Map) return null;
    return SignedInAccount.fromJson(raw.cast<String, dynamic>());
  }

  Future<void> write(SignedInAccount account) =>
      _store.update((Map<String, dynamic> doc) async => doc[_key] = account.toJson());

  Future<void> clear() => _store.update((Map<String, dynamic> doc) async => doc.remove(_key));
}
