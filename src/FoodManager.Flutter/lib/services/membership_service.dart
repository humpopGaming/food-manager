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
/// at invite time (spec 016, FR-003). A member is named by a random
/// [memberId], never by their device id, which the server keeps private.
class MembershipInfo {
  MembershipInfo({
    required this.memberId,
    required this.label,
    required this.isOwner,
    required this.joinedAt,
    this.isYou = false,
  });

  final String memberId;
  final String label;
  final bool isOwner;
  final DateTime joinedAt;

  /// True for this device's own membership.
  final bool isYou;

  factory MembershipInfo.fromJson(Map<String, dynamic> json) => MembershipInfo(
        // A cache written before member ids held `deviceId`; the next fetch replaces it.
        memberId: (json['memberId'] ?? json['deviceId']) as String,
        label: json['label'] as String,
        isOwner: json['isOwner'] as bool,
        joinedAt: DateTime.parse(json['joinedAt'] as String),
        isYou: json['isYou'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'memberId': memberId,
        'label': label,
        'isOwner': isOwner,
        'joinedAt': joinedAt.toUtc().toIso8601String(),
        'isYou': isYou,
      };
}

/// Thrown by a mutating [MembershipService] call attempted while
/// [ConnectivityService.isOffline] is true — surfaced by the UI as a "needs
/// connection" message rather than hanging or failing silently (constitution
/// graceful-degradation rule, spec 016 FR-011).
class MembershipOfflineException implements Exception {}

/// Calls `GET`/`DELETE /households/{householdId}/members[/{memberId}]`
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
        response = await _get(
          '$_baseUrl/households/$householdId/members?deviceId=${Uri.encodeQueryComponent(info.deviceId)}',
          info,
        );
      } on MembershipRequestException catch (e) {
        if (e.statusCode != HttpStatus.notFound) rethrow;
        await _dropCache(householdId);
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

  /// Who [getMembers] still lists. Read after a removal: it is empty if the household has gone
  /// (#152). Used to drop people from a list on screen, never to add them, so a cached fallback
  /// that predates the removal cannot bring the removed person back.
  Future<Set<String>> memberIds(String householdId) async =>
      (await getMembers(householdId)).map((MembershipInfo m) => m.memberId).toSet();

  /// Owner-only: removes the member [memberId] (from [getMembers]) from
  /// [householdId]. Throws [MembershipOfflineException] rather than
  /// attempting the call while offline (FR-011).
  ///
  /// The server answers 404 only when the household itself is gone (#152), so the member is already
  /// removed: this completes normally and drops the cached members, as [getMembers] does.
  Future<void> removeMember(String householdId, String memberId) async {
    if (_connectivityService.isOffline.value) {
      throw MembershipOfflineException();
    }
    final HouseholdInfo info = await _householdRepository.read();
    try {
      await _delete(
        '$_baseUrl/households/$householdId/members/${Uri.encodeComponent(memberId)}'
        '?callerDeviceId=${Uri.encodeQueryComponent(info.deviceId)}',
        info,
      );
    } on MembershipRequestException catch (e) {
      if (e.statusCode != HttpStatus.notFound) rethrow;
      await _dropCache(householdId);
    }
  }

  /// Any member: removes this device's own membership from [householdId].
  Future<void> leave(String householdId) async {
    // Read first, as before: the device file is created here on a fresh
    // install, before the offline check in [removeMember].
    await _householdRepository.read();
    await removeMember(householdId, 'me');
  }

  Future<List<MembershipInfo>> _readCache(String householdId) async {
    final Map<String, dynamic> doc = await _cache.read();
    final Object? raw = doc[householdId];
    if (raw is! List) return <MembershipInfo>[];
    return raw.map((dynamic e) => MembershipInfo.fromJson((e as Map).cast<String, dynamic>())).toList();
  }

  Future<void> _dropCache(String householdId) =>
      _cache.update((Map<String, dynamic> doc) async => doc.remove(householdId));

  Future<void> _writeCache(String householdId, List<MembershipInfo> members) => _cache.update(
        (Map<String, dynamic> doc) async =>
            doc[householdId] = members.map((MembershipInfo m) => m.toJson()).toList(),
      );

  Future<List<dynamic>> _get(String url, HouseholdInfo info) async {
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request = await httpClient.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
      request.headers.set(deviceSecretHeader, info.deviceSecret);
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

  Future<void> _delete(String url, HouseholdInfo info) async {
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request =
          await httpClient.deleteUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
      request.headers.set(deviceSecretHeader, info.deviceSecret);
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
