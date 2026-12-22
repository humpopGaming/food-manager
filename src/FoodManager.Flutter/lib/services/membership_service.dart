import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../models/household_info.dart';
import 'api_config.dart';
import 'connectivity_service.dart';
import 'error_reporting_service.dart' show ErrorReporter;
import 'household_repository.dart';
import 'json_store.dart';

const String _devHost = '10.0.2.2';

/// One row of `GET /households/{id}/members` (contracts/members.md) — the
/// server holds no name/email for a member, only an owner-assigned label set
/// at invite time (spec 016, FR-003).
class MembershipInfo {
  MembershipInfo({
    required this.deviceId,
    required this.label,
    required this.isOwner,
    required this.joinedAt,
  });

  final String deviceId;
  final String label;
  final bool isOwner;
  final DateTime joinedAt;

  factory MembershipInfo.fromJson(Map<String, dynamic> json) => MembershipInfo(
        deviceId: json['deviceId'] as String,
        label: json['label'] as String,
        isOwner: json['isOwner'] as bool,
        joinedAt: DateTime.parse(json['joinedAt'] as String),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'deviceId': deviceId,
        'label': label,
        'isOwner': isOwner,
        'joinedAt': joinedAt.toUtc().toIso8601String(),
      };
}

/// Thrown by a mutating [MembershipService] call attempted while
/// [ConnectivityService.isOffline] is true — surfaced by the UI as a "needs
/// connection" message rather than hanging or failing silently (constitution
/// graceful-degradation rule, spec 016 FR-011).
class MembershipOfflineException implements Exception {}

/// Calls `GET`/`DELETE /households/{householdId}/members[/{deviceId}]`
/// (contracts/members.md): lists a shared list's members, lets the owner
/// remove someone else, and lets any member remove themselves (leave).
/// Reads render from a last-known-good [JsonStore] cache when offline or on
/// network failure (FR-011); mutating calls refuse outright when offline
/// rather than attempting (and likely hanging on) a doomed request.
class MembershipService {
  MembershipService({
    required HouseholdRepository householdRepository,
    required ConnectivityService connectivityService,
    String baseUrl = apiBaseUrl,
    JsonStore? cacheStore,
    ErrorReporter? onError,
  })  : _onError = onError,
        _householdRepository = householdRepository,
        _connectivityService = connectivityService,
        _baseUrl = baseUrl,
        _cache = cacheStore ??
            JsonStore(
              fileName: 'membership_cache.json',
              seedAssetPath: 'assets/data/membership_cache.json',
            );

  final HouseholdRepository _householdRepository;
  final ConnectivityService _connectivityService;
  final String _baseUrl;
  final JsonStore _cache;
  final ErrorReporter? _onError;

  /// Never throws. A 404 means the server no longer has this household (deleted, or the list was
  /// shared against another environment): an expected answer, so nothing is reported and its cached
  /// members are dropped (#130). The list itself is left as it is.
  Future<List<MembershipInfo>> getMembers(String householdId) async {
    if (_connectivityService.isOffline.value) {
      return _readCache(householdId);
    }
    try {
      final HouseholdInfo info = await _householdRepository.read();
      final List<dynamic> response;
      try {
        response = await _get('$_baseUrl/households/$householdId/members?deviceId=${info.deviceId}');
      } on MembershipRequestException catch (e) {
        if (e.statusCode != HttpStatus.notFound) rethrow;
        await _cache.update((Map<String, dynamic> doc) async => doc.remove(householdId));
        return <MembershipInfo>[];
      }
      final List<MembershipInfo> members =
          response.map((dynamic e) => MembershipInfo.fromJson(e as Map<String, dynamic>)).toList();
      await _writeCache(householdId, members);
      return members;
    } catch (error, stack) {
      _onError?.call(error, stack, 'membership.get_members');
      return _readCache(householdId);
    }
  }

  /// Owner-only: removes [deviceId] from [householdId]. Throws
  /// [MembershipOfflineException] rather than attempting the call while
  /// offline (FR-011).
  Future<void> removeMember(String householdId, String deviceId) async {
    if (_connectivityService.isOffline.value) {
      throw MembershipOfflineException();
    }
    final HouseholdInfo info = await _householdRepository.read();
    await _delete(
      '$_baseUrl/households/$householdId/members/$deviceId?callerDeviceId=${info.deviceId}',
    );
  }

  /// Any member: removes this device's own membership from [householdId].
  Future<void> leave(String householdId) async {
    final HouseholdInfo info = await _householdRepository.read();
    await removeMember(householdId, info.deviceId);
  }

  Future<List<MembershipInfo>> _readCache(String householdId) async {
    final Map<String, dynamic> doc = await _cache.read();
    final Object? raw = doc[householdId];
    if (raw is! List) return <MembershipInfo>[];
    return raw.map((dynamic e) => MembershipInfo.fromJson((e as Map).cast<String, dynamic>())).toList();
  }

  Future<void> _writeCache(String householdId, List<MembershipInfo> members) => _cache.update(
        (Map<String, dynamic> doc) async =>
            doc[householdId] = members.map((MembershipInfo m) => m.toJson()).toList(),
      );

  Future<List<dynamic>> _get(String url) async {
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request = await httpClient.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      final String responseBody = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MembershipRequestException(statusCode: response.statusCode, body: responseBody);
      }
      return jsonDecode(responseBody) as List<dynamic>;
    } finally {
      httpClient.close(force: true);
    }
  }

  Future<void> _delete(String url) async {
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request =
          await httpClient.deleteUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      final String responseBody = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MembershipRequestException(statusCode: response.statusCode, body: responseBody);
      }
    } finally {
      httpClient.close(force: true);
    }
  }
}

/// A non-2xx response from a members-contract endpoint.
class MembershipRequestException implements Exception {
  MembershipRequestException({required this.statusCode, required this.body});
  final int statusCode;
  final String body;

  @override
  String toString() => 'MembershipRequestException($statusCode)';
}
