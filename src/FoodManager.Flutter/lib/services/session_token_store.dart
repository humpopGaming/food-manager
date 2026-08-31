import 'dart:convert';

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

/// The device-side half of a `ConnectAttempt` (data-model.md §PendingConnectAttempt),
/// held so the foreground resume-poll can survive a process death.
enum ConnectEntryPoint { list, settings }

enum ConnectStage { started, intro, launched, returned, confirming, designating }

class PendingConnectAttempt {
  const PendingConnectAttempt({
    required this.nonce,
    required this.codeVerifier,
    required this.entryPoint,
    required this.startedAt,
    this.originatingListId,
    this.originatingListName,
    this.lastStage = ConnectStage.started,
    this.initiatingGoogleSubject,
  });

  final String nonce;
  final String codeVerifier;
  final ConnectEntryPoint entryPoint;
  final DateTime startedAt;
  final String? originatingListId;
  final String? originatingListName;
  final ConnectStage lastStage;
  final String? initiatingGoogleSubject;

  PendingConnectAttempt copyWith({ConnectStage? lastStage}) => PendingConnectAttempt(
        nonce: nonce,
        codeVerifier: codeVerifier,
        entryPoint: entryPoint,
        startedAt: startedAt,
        originatingListId: originatingListId,
        originatingListName: originatingListName,
        lastStage: lastStage ?? this.lastStage,
        initiatingGoogleSubject: initiatingGoogleSubject,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'nonce': nonce,
        'codeVerifier': codeVerifier,
        'entryPoint': entryPoint.name,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'originatingListId': originatingListId,
        'originatingListName': originatingListName,
        'lastStage': lastStage.name,
        'initiatingGoogleSubject': initiatingGoogleSubject,
      };

  static PendingConnectAttempt fromJson(Map<String, dynamic> json) => PendingConnectAttempt(
        nonce: json['nonce'] as String,
        codeVerifier: json['codeVerifier'] as String,
        entryPoint: ConnectEntryPoint.values.firstWhere(
          (ConnectEntryPoint e) => e.name == json['entryPoint'],
          orElse: () => ConnectEntryPoint.list,
        ),
        startedAt: DateTime.parse(json['startedAt'] as String),
        originatingListId: json['originatingListId'] as String?,
        originatingListName: json['originatingListName'] as String?,
        lastStage: ConnectStage.values.firstWhere(
          (ConnectStage s) => s.name == json['lastStage'],
          orElse: () => ConnectStage.started,
        ),
        initiatingGoogleSubject: json['initiatingGoogleSubject'] as String?,
      );
}

/// Holds the long-lived app session token, the in-flight PKCE verifier, and the
/// pending connect attempt in **platform secure storage** — never `JsonStore`
/// (research.md §5): the session token grants ongoing account write access and
/// has no short expiry, so a rooted or backed-up device must not leak it.
class SessionTokenStore {
  SessionTokenStore({SecureKeyValueStore? store})
      : _store = store ?? const _RealSecureKeyValueStore();

  static const String _sessionTokenKey = 'alexa_session_token';
  static const String _pendingAttemptKey = 'alexa_pending_connect_attempt';

  final SecureKeyValueStore _store;

  Future<String?> readSessionToken() => _store.read(_sessionTokenKey);

  Future<void> writeSessionToken(String token) => _store.write(_sessionTokenKey, token);

  Future<void> clearSessionToken() => _store.delete(_sessionTokenKey);

  Future<PendingConnectAttempt?> readPendingAttempt() async {
    final String? raw = await _store.read(_pendingAttemptKey);
    if (raw == null || raw.isEmpty) return null;
    return PendingConnectAttempt.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> writePendingAttempt(PendingConnectAttempt attempt) =>
      _store.write(_pendingAttemptKey, jsonEncode(attempt.toJson()));

  Future<void> clearPendingAttempt() => _store.delete(_pendingAttemptKey);

  /// The in-flight PKCE verifier lives on the pending attempt; this is a
  /// convenience read for the redirect exchange.
  Future<String?> readPkceVerifier() async => (await readPendingAttempt())?.codeVerifier;
}
