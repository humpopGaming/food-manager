import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:uuid/uuid.dart';

import '../models/category.dart';
import '../models/household_info.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import 'api_config.dart';
import 'category_repository.dart';
import 'json_store.dart';
import 'list_repository.dart';
import 'session_token_store.dart';
import 'transient_retry.dart';

const String _devHost = '10.0.2.2';

/// The signed-in user's current Alexa-linking status — the single model every list drawer,
/// `shopping_list_page`, `lists_home_page` and `settings_page` renders from
/// (contracts/user-voice-list-api.md `GET /users/me`; spec 012 extends it in place, research.md §7).
class VoiceLinkStatus {
  VoiceLinkStatus({
    required this.email,
    required this.name,
    required this.designatedHouseholdId,
    required this.designatedListName,
    required this.alexaLinked,
    this.signedIn = false,
    this.isStale = false,
  });

  final String email;
  final String name;

  /// The household GUID Alexa is currently designated to use (the server maps it from
  /// `account.DesignatedHouseholdId`). The drawer answers "is *this* list the voice list?" by
  /// comparing it against `list.householdId`. Null → linked but no list chosen.
  final String? designatedHouseholdId;
  final String? designatedListName;
  final bool alexaLinked;

  /// The app holds a valid session credential — independent of [alexaLinked]: the two
  /// capabilities of one account (FR-001).
  final bool signedIn;

  /// True when the most recent refresh failed; the UI shows last-known state plus a
  /// "couldn't refresh" affordance and keeps non-Alexa actions live (FR-028, spec 009 posture).
  final bool isStale;

  VoiceLinkStatus copyWith({bool? isStale}) => VoiceLinkStatus(
        email: email,
        name: name,
        designatedHouseholdId: designatedHouseholdId,
        designatedListName: designatedListName,
        alexaLinked: alexaLinked,
        signedIn: signedIn,
        isStale: isStale ?? this.isStale,
      );

  static VoiceLinkStatus fromJson(Map<String, dynamic> j) => VoiceLinkStatus(
        email: (j['email'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        designatedHouseholdId: j['designatedHouseholdId'] as String?,
        designatedListName: j['designatedListName'] as String?,
        alexaLinked: (j['alexaLinked'] as bool?) ?? false,
        signedIn: (j['signedIn'] as bool?) ?? false,
      );

  /// The stable fields only — [isStale] is a per-session network-health flag and is never
  /// persisted (a rehydrated status is re-flagged stale until the first live refresh).
  Map<String, dynamic> toJson() => <String, dynamic>{
        'email': email,
        'name': name,
        'designatedHouseholdId': designatedHouseholdId,
        'designatedListName': designatedListName,
        'alexaLinked': alexaLinked,
        'signedIn': signedIn,
      };
}

/// The outcome of a `POST /link-status/poll` by-identity call (contracts/link-status-api.md).
class LinkStatusResult {
  LinkStatusResult({
    required this.status,
    this.sessionToken,
    this.voiceLinkStatus,
    this.voiceListSet,
    this.designationSkipped,
    this.httpStatus,
    this.alexaPreviouslyLinked = false,
  });

  /// `linked` | `not_linked` | `error`.
  final String status;

  /// The HTTP status behind a `status == 'error'` result (null for any other result), so the caller
  /// can tell a rejected sign-in (401) from a server fault instead of treating every failure alike.
  final int? httpStatus;
  final String? sessionToken;
  final VoiceLinkStatus? voiceLinkStatus;

  /// `auto` | `prompt` | `pending_local` | null.
  final String? voiceListSet;

  /// `not_owner` | null.
  final String? designationSkipped;

  /// On `not_linked`: this account's Alexa link was removed here (Disconnect). Alexa still shows the
  /// skill as enabled then, so reconnecting means disabling and re-enabling it there.
  final bool alexaPreviouslyLinked;

  bool get isLinked => status == 'linked';
}

/// Persists this device's stable identity (`household.json`): a `deviceId`
/// generated once on first read. Per-list sharing state lives on
/// `ShoppingList` (spec 006, `ListRepository.setHouseholdId`).
///
/// Also calls the Alexa account-linking endpoints (spec 007,
/// contracts/user-voice-list-api.md) — designating/reading/disconnecting a
/// voice list — using the same `dart:io HttpClient` pattern as
/// `InviteService` rather than adding an HTTP package.
class HouseholdRepository {
  HouseholdRepository({
    ListRepository? listRepository,
    CategoryRepository? categoryRepository,
    String baseUrl = apiBaseUrl,
    SessionTokenStore? sessionTokenStore,
    List<Duration> retryDelays = kThrottleRetryDelays,
  })  : _retryDelays = retryDelays,
        _store = JsonStore(
          fileName: 'household.json',
          seedAssetPath: 'assets/data/household.json',
        ),
        _listRepository = listRepository,
        _categoryRepository = categoryRepository,
        _baseUrl = baseUrl,
        _sessionTokenStore = sessionTokenStore;

  static const Uuid _uuid = Uuid();

  final JsonStore _store;
  final ListRepository? _listRepository;
  final CategoryRepository? _categoryRepository;
  final String _baseUrl;
  final SessionTokenStore? _sessionTokenStore;

  Future<HouseholdInfo> read() {
    return _store.update((Map<String, dynamic> doc) async {
      String? deviceId = doc['deviceId'] as String?;
      if (deviceId == null) {
        deviceId = _uuid.v4();
        doc['deviceId'] = deviceId;
      }
      // Installs from before device secrets keep their deviceId and gain a
      // secret; the server registers it on this device's next call.
      String? deviceSecret = doc['deviceSecret'] as String?;
      if (deviceSecret == null || deviceSecret.isEmpty) {
        deviceSecret = newDeviceSecret();
        doc['deviceSecret'] = deviceSecret;
      }
      return HouseholdInfo(deviceId: deviceId, deviceSecret: deviceSecret);
    });
  }

  /// Forgets this phone's identity; the next [read] makes a new one.
  Future<void> resetIdentity() => _store.update((Map<String, dynamic> doc) async {
        doc.remove('deviceId');
        doc.remove('deviceSecret');
      });

  /// Designates [listId] as the signed-in user's Alexa voice list (spec 007,
  /// FR-002/FR-003/FR-009 — also used to change an existing designation,
  /// US5). If [listId] has never been shared, seeds a new household from its
  /// current items/categories, mirroring `InviteService.generateInvite`'s
  /// new-household branch; if already shared, only the caller's Google
  /// membership is added server-side. Returns the (possibly newly created)
  /// household id.
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    final HouseholdInfo info = await read();
    final ShoppingList list = await _listRepository!.getById(listId);
    final String? bearer = await _sessionTokenStore?.readSessionToken();

    Future<Map<String, dynamic>> designate({required bool seedFromLocal}) async {
      final Map<String, dynamic> body = <String, dynamic>{
        'googleIdToken': googleIdToken,
        'deviceId': info.deviceId,
      };
      if (!seedFromLocal) {
        body['householdId'] = list.householdId;
      } else {
        body['listName'] = list.name;
        final List<Category> categories = await _categoryRepository!.getAll();
        final Map<String, String> categoryNames = <String, String>{
          for (final Category c in categories) c.id: c.name,
        };
        body['items'] = list.items.map((ShoppingItem i) => _itemDto(i, categoryNames)).toList();
        body['categories'] = categories.map((Category c) => _categoryDto(c, list.categoryOrder)).toList();
      }
      return _send('POST', '$_baseUrl/users/me/voice-list',
          body: body, bearerToken: bearer, deviceSecret: info.deviceSecret);
    }

    Map<String, dynamic> response;
    bool recreated = false;
    if (list.householdId == null) {
      response = await designate(seedFromLocal: true);
    } else {
      try {
        response = await designate(seedFromLocal: false);
      } on HouseholdRequestException catch (e) {
        // 404: this server has no household with that id. The list says it is shared, but its copy
        // lives somewhere else or is gone (local data carried over from another environment, or the
        // household was deleted), so there is nothing here to point Alexa at. Create it afresh from
        // the local list, exactly as for a never-shared one. Any other failure (403: not the
        // owner) is a real answer and surfaces.
        if (e.statusCode != 404) rethrow;
        response = await designate(seedFromLocal: true);
        recreated = true;
      }
    }
    final String householdId = response['householdId'] as String;

    if (list.householdId == null || recreated) {
      await _listRepository.setHouseholdId(listId, householdId, info.deviceId);
    }

    return householdId;
  }

  /// Reads the signed-in user's current Alexa-linking status. Authenticates with the stored app
  /// session token (bearer) when one is present, falling back to [googleIdToken] otherwise
  /// (contracts/session-token-auth.md). A `401` on the bearer path wipes the stored token — the
  /// server is authoritative about validity (FR-012).
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    final String? bearer = await _sessionTokenStore?.readSessionToken();
    String url = '$_baseUrl/users/me';
    if (bearer == null && googleIdToken.isNotEmpty) {
      url = Uri.parse(url).replace(queryParameters: <String, String>{'googleIdToken': googleIdToken}).toString();
    }
    try {
      final Map<String, dynamic> response = await _send('GET', url, bearerToken: bearer);
      return VoiceLinkStatus.fromJson(response);
    } on HouseholdRequestException catch (e) {
      if (e.statusCode == 401 && bearer != null) {
        await _sessionTokenStore?.clearSessionToken();
      }
      rethrow;
    }
  }

  /// Asks the server whether the signed-in Google identity now has an Alexa link
  /// (contracts/link-status-api.md `POST /link-status/poll`, by-identity mode). Called after the
  /// user has been sent to Alexa to enable the skill. When [originatingListId] is given and the
  /// user owns that list, the server also designates it as the voice list. The Google ID token
  /// travels in the JSON body, never the query string, so it is never captured in an access log /
  /// `Referer` / browser history (F5).
  Future<LinkStatusResult> linkStatus({
    required String googleIdToken,
    String? originatingListId,
    String? originatingListName,
  }) async {
    final HouseholdInfo info = await read();
    final Map<String, dynamic> body = <String, dynamic>{
      'googleIdToken': googleIdToken,
      if (originatingListId != null) 'originatingListId': originatingListId,
      if (originatingListName != null) 'originatingListName': originatingListName,
      'deviceId': info.deviceId,
    };
    try {
      return _linkStatusResult(
          await _send('POST', '$_baseUrl/link-status/poll', body: body, deviceSecret: info.deviceSecret));
    } on HouseholdRequestException catch (e) {
      return LinkStatusResult(status: 'error', httpStatus: e.statusCode);
    }
  }

  /// The same Alexa link check as [linkStatus], but by *account*: the caller is identified by the
  /// stored app session token (`Authorization: Bearer`), so it works for a user who signed in with
  /// any method, not just Google (spec 030, `POST /link-status/poll` bearer path). A `401` — the
  /// token was revoked server-side — wipes the stored token and reports `error`, like [linkStatus].
  Future<LinkStatusResult> linkStatusByAccount({String? originatingListId, String? originatingListName}) async {
    final String? bearer = await _sessionTokenStore?.readSessionToken();
    if (bearer == null) return LinkStatusResult(status: 'error');
    final HouseholdInfo info = await read();
    final Map<String, dynamic> body = <String, dynamic>{
      if (originatingListId != null) 'originatingListId': originatingListId,
      if (originatingListName != null) 'originatingListName': originatingListName,
      'deviceId': info.deviceId,
    };
    try {
      return _linkStatusResult(await _send('POST', '$_baseUrl/link-status/poll',
          body: body, bearerToken: bearer, deviceSecret: info.deviceSecret));
    } on HouseholdRequestException catch (e) {
      if (e.statusCode == 401) await _sessionTokenStore?.clearSessionToken();
      return LinkStatusResult(status: 'error', httpStatus: e.statusCode);
    }
  }

  LinkStatusResult _linkStatusResult(Map<String, dynamic> j) {
    final String status = (j['status'] as String?) ?? 'not_linked';
    return LinkStatusResult(
      status: status,
      sessionToken: j['sessionToken'] as String?,
      voiceListSet: j['voiceListSet'] as String?,
      designationSkipped: j['designationSkipped'] as String?,
      alexaPreviouslyLinked: (j['alexaPreviouslyLinked'] as bool?) ?? false,
      voiceLinkStatus: status == 'linked' ? VoiceLinkStatus.fromJson(j) : null,
    );
  }

  /// Signs the calling device out (spec 012, contracts/session-token-auth.md `POST
  /// /users/me/sign-out`). Throws [HouseholdRequestException] with status 409 while the account
  /// still has an active Alexa link and [disconnectAlexa] is false — the caller surfaces the
  /// combined "Disconnect Alexa & sign out" instead. On success the local session token is wiped;
  /// the server retains the account so re-signing-in restores it (FR-031).
  Future<void> signOut({bool disconnectAlexa = false, String? googleIdToken}) async {
    final Uri uri = Uri.parse('$_baseUrl/users/me/sign-out').replace(
      queryParameters: disconnectAlexa ? <String, String>{'disconnectAlexa': 'true'} : null,
    );
    await _sendWithSessionFallback('POST', uri.toString(),
        body: <String, dynamic>{'googleIdToken': googleIdToken});
    await _sessionTokenStore?.clearSessionToken();
  }

  /// Disconnects the signed-in user's Alexa link (FR-008). Idempotent.
  Future<void> disconnectAlexa(String googleIdToken) async {
    await _sendWithSessionFallback('DELETE', '$_baseUrl/users/me/alexa-link',
        body: <String, dynamic>{'googleIdToken': googleIdToken});
  }

  /// Unlinks whichever list is currently the Alexa voice list, without disconnecting the Alexa
  /// OAuth link itself (that's [disconnectAlexa]) — goes back to "linked, no list yet" (FR-016)
  /// rather than forcing a full reconnect. Idempotent.
  Future<void> unlinkVoiceList(String googleIdToken) async {
    await _sendWithSessionFallback('DELETE', '$_baseUrl/users/me/voice-list',
        body: <String, dynamic>{'googleIdToken': googleIdToken});
  }

  /// Permanently deletes the signed-in user's server account (spec 020, `DELETE /users/me`):
  /// the Alexa link, session tokens and account record. The local session token is wiped only
  /// after the server confirms, so a failed attempt can simply be retried with the same
  /// credential. Shared lists the user owns must be deleted first (see `AccountDeletionService`).
  Future<void> deleteAccount(String googleIdToken) async {
    await _sendWithSessionFallback('DELETE', '$_baseUrl/users/me',
        body: <String, dynamic>{'googleIdToken': googleIdToken});
    await _sessionTokenStore?.clearSessionToken();
  }

  /// Owner-only server-side delete of a shared list (`DELETE /households/{id}?deviceId=`).
  /// Idempotent: the server answers 204 when the household is already gone.
  Future<void> deleteHousehold(String householdId, String deviceId) async {
    await _send('DELETE', '$_baseUrl/households/$householdId?deviceId=${Uri.encodeQueryComponent(deviceId)}',
        deviceSecret: (await read()).deviceSecret);
  }

  /// Sends with the stored session token (bearer), and on a `401` — the token was revoked
  /// server-side — clears it and retries once unauthenticated so the `googleIdToken` in the body
  /// resolves the account instead. Without this a revoked token permanently bricks disconnect /
  /// unlink / sign-out on that device (F4); mirrors [fetchVoiceLinkStatus]'s existing handling.
  Future<Map<String, dynamic>> _sendWithSessionFallback(String method, String url, {Map<String, dynamic>? body}) async {
    final String? bearer = await _sessionTokenStore?.readSessionToken();
    try {
      return await _send(method, url, body: body, bearerToken: bearer);
    } on HouseholdRequestException catch (e) {
      if (e.statusCode == 401 && bearer != null) {
        await _sessionTokenStore?.clearSessionToken();
        return await _send(method, url, body: body);
      }
      rethrow;
    }
  }

  Map<String, dynamic> _itemDto(ShoppingItem item, Map<String, String> categoryNames) => <String, dynamic>{
        'id': item.id,
        'name': item.name,
        'quantity': item.quantity,
        'unit': item.unit,
        'categoryId': item.categoryId,
        'categoryName': categoryNames[item.categoryId] ?? '',
        'source': item.source == ItemSource.manual ? 'Manual' : 'Voice',
        'isPurchased': item.isPurchased,
        'note': item.note,
        'isStruck': item.isStruck,
        'checkedAt': item.checkedAt?.toUtc().toIso8601String(),
        'createdAt': item.createdAt.toUtc().toIso8601String(),
        'updatedAt': item.updatedAt.toUtc().toIso8601String(),
      };

  Map<String, dynamic> _categoryDto(Category c, List<String> categoryOrder) => <String, dynamic>{
        'id': c.id,
        'name': c.name,
        'displayOrder': categoryOrder.contains(c.id) ? categoryOrder.indexOf(c.id) : categoryOrder.length,
        'isSystemDefault': c.isSystemDefault,
      };

  /// Waits before each retry of a throttled/unavailable answer (see [retryTransient]).
  final List<Duration> _retryDelays;

  /// [deviceSecret] proves this device on calls that act for it as a list
  /// member or owner (see [HouseholdInfo]); other calls leave it out.
  Future<Map<String, dynamic>> _send(String method, String url,
      {Map<String, dynamic>? body, String? bearerToken, String? deviceSecret}) {
    return retryTransient<Map<String, dynamic>>(
      () => _sendOnce(method, url, body: body, bearerToken: bearerToken, deviceSecret: deviceSecret),
      isTransient: (Object e) => e is HouseholdRequestException && isRetryableStatus(e.statusCode, method),
      delays: _retryDelays,
    );
  }

  Future<Map<String, dynamic>> _sendOnce(String method, String url,
      {Map<String, dynamic>? body, String? bearerToken, String? deviceSecret}) async {
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request =
          await httpClient.openUrl(method, Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (deviceSecret != null) {
        request.headers.set(deviceSecretHeader, deviceSecret);
      }
      if (bearerToken != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }

      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      final String responseBody = await utf8.decoder.bind(response).join();

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HouseholdRequestException(statusCode: response.statusCode, body: responseBody);
      }
      return responseBody.isEmpty ? <String, dynamic>{} : jsonDecode(responseBody) as Map<String, dynamic>;
    } finally {
      httpClient.close(force: true);
    }
  }
}

/// 32 random bytes from a secure generator, base64url without padding.
String newDeviceSecret() {
  final Random random = Random.secure();
  return base64Url
      .encode(List<int>.generate(32, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

/// A non-2xx response from a user-voice-list-api.md endpoint.
class HouseholdRequestException implements Exception {
  HouseholdRequestException({required this.statusCode, required this.body});
  final int statusCode;
  final String body;

  @override
  String toString() => 'HouseholdRequestException($statusCode): $body';
}
