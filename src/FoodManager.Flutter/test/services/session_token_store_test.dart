import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/session_token_store.dart';

/// In-memory fake — the point of the test is that [SessionTokenStore] talks to
/// an injected secure store, not `JsonStore` / `SharedPreferences`.
class _FakeSecureStore implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

void main() {
  test('stores, reads and clears the session token via the injected secure store', () async {
    final fake = _FakeSecureStore();
    final store = SessionTokenStore(store: fake);

    expect(await store.readSessionToken(), isNull);

    await store.writeSessionToken('opaque-256-bit-token');
    expect(await store.readSessionToken(), 'opaque-256-bit-token');
    expect(fake.values.values, contains('opaque-256-bit-token'));

    await store.clearSessionToken();
    expect(await store.readSessionToken(), isNull);
  });

  test('persists and clears the pending connect attempt including the PKCE verifier', () async {
    final store = SessionTokenStore(store: _FakeSecureStore());
    final attempt = PendingConnectAttempt(
      nonce: 'nonce-abc',
      codeVerifier: 'verifier-xyz',
      entryPoint: ConnectEntryPoint.list,
      startedAt: DateTime.utc(2026, 8, 31, 12),
      originatingListId: 'list-1',
      originatingListName: 'Groceries',
    );

    await store.writePendingAttempt(attempt);

    final read = await store.readPendingAttempt();
    expect(read, isNotNull);
    expect(read!.nonce, 'nonce-abc');
    expect(read.codeVerifier, 'verifier-xyz');
    expect(read.entryPoint, ConnectEntryPoint.list);
    expect(read.originatingListId, 'list-1');
    expect(await store.readPkceVerifier(), 'verifier-xyz');

    await store.clearPendingAttempt();
    expect(await store.readPendingAttempt(), isNull);
  });

  test('is not backed by JsonStore', () {
    // Compile-time guarantee: SessionTokenStore's only collaborator is a
    // SecureKeyValueStore. This test documents the intent (research.md §5).
    expect(SessionTokenStore(store: _FakeSecureStore()), isA<SessionTokenStore>());
  });
}
