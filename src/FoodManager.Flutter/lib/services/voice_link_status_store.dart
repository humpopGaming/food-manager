import 'household_repository.dart' show VoiceLinkStatus;
import 'json_store.dart';

/// Persists the last-known [VoiceLinkStatus] locally so a cold start can render the drawer's
/// Alexa state immediately, without waiting on (or blocking behind) a network refresh.
///
/// Non-sensitive by design — it holds the account email, the linked flag and the designated
/// list name, but no credential (the session token lives in `SessionTokenStore`'s secure
/// storage). `JsonStore` is therefore the right home, alongside the shopping list and
/// categories. The transient [VoiceLinkStatus.isStale] flag is never written.
class VoiceLinkStatusStore {
  VoiceLinkStatusStore({JsonStore? store})
      : _store = store ??
            JsonStore(
              fileName: 'voice_link_status.json',
              seedAssetPath: 'assets/data/voice_link_status.json',
            );

  static const String _key = 'status';

  final JsonStore _store;

  /// The persisted status, or null if none has been stored yet (or the document is empty).
  Future<VoiceLinkStatus?> read() async {
    final Map<String, dynamic> doc = await _store.read();
    final Object? raw = doc[_key];
    if (raw is! Map) return null;
    return VoiceLinkStatus.fromJson(raw.cast<String, dynamic>());
  }

  Future<void> write(VoiceLinkStatus status) =>
      _store.update((Map<String, dynamic> doc) async => doc[_key] = status.toJson());

  Future<void> clear() =>
      _store.update((Map<String, dynamic> doc) async => doc.remove(_key));
}
