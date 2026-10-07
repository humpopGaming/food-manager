import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Seam between [SessionTokenStore] and the real `flutter_secure_storage`
/// plugin, so tests inject a fake instead of driving Android Keystore
/// platform channels (same injectable-seam shape as `GoogleAuthClient`).
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _RealSecureKeyValueStore implements SecureKeyValueStore {
  const _RealSecureKeyValueStore();

  // flutter_secure_storage 11+ uses the Android Keystore-backed implementation by default.
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// The real Keystore-backed store. Keystore keys are not part of Android Auto Backup, so anything
/// held here is *not* carried onto a freshly installed / restored app.
const SecureKeyValueStore platformSecureStore = _RealSecureKeyValueStore();

/// Which entry point started an Alexa connect / manage action — a list drawer or Settings.
enum ConnectEntryPoint { list, settings }

/// Holds the long-lived app session token in **platform secure storage** — never `JsonStore`
/// (research.md §5): the token grants ongoing account write access and has no short expiry, so a
/// rooted or backed-up device must not leak it.
class SessionTokenStore {
  SessionTokenStore({SecureKeyValueStore? store})
      : _store = store ?? const _RealSecureKeyValueStore();

  static const String _sessionTokenKey = 'alexa_session_token';

  final SecureKeyValueStore _store;

  Future<String?> readSessionToken() => _store.read(_sessionTokenKey);

  Future<void> writeSessionToken(String token) => _store.write(_sessionTokenKey, token);

  Future<void> clearSessionToken() => _store.delete(_sessionTokenKey);
}
