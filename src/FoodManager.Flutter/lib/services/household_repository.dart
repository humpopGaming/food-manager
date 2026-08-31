import 'dart:convert';
import 'dart:io';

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
    this.lastFetchedAt,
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

  final DateTime? lastFetchedAt;

  /// True when the most recent refresh failed; the UI shows last-known state plus a
  /// "couldn't refresh" affordance and keeps non-Alexa actions live (FR-028, spec 009 posture).
  final bool isStale;

  VoiceLinkStatus copyWith({bool? isStale, DateTime? lastFetchedAt}) => VoiceLinkStatus(
        email: email,
        name: name,
        designatedHouseholdId: designatedHouseholdId,
        designatedListName: designatedListName,
        alexaLinked: alexaLinked,
        signedIn: signedIn,
        lastFetchedAt: lastFetchedAt ?? this.lastFetchedAt,
        isStale: isStale ?? this.isStale,
      );

  static VoiceLinkStatus fromJson(Map<String, dynamic> j) => VoiceLinkStatus(
        email: (j['email'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        designatedHouseholdId: j['designatedHouseholdId'] as String?,
        designatedListName: j['designatedListName'] as String?,
        alexaLinked: (j['alexaLinked'] as bool?) ?? false,
        signedIn: (j['signedIn'] as bool?) ?? false,
        lastFetchedAt: DateTime.now(),
      );
}

/// The outcome of a `GET /link-status` call (contracts/link-status-api.md).
class LinkStatusResult {
  LinkStatusResult({
    required this.status,
    this.sessionToken,
    this.voiceLinkStatus,
    this.voiceListSet,
    this.designationSkipped,
    this.identityChanged = false,
    this.previousGoogleSubject,
    this.completingEmail,
    this.via,
  });

  /// `linked` | `pending` | `not_linked` | `unknown` | `expired` | `invalid_grant`.
  final String status;
  final String? sessionToken;
  final VoiceLinkStatus? voiceLinkStatus;

  /// `auto` | `prompt` | null.
  final String? voiceListSet;

  /// `not_owner` | null.
  final String? designationSkipped;
  final bool identityChanged;
  final String? previousGoogleSubject;

  /// The email the link actually completed as, when it differs from the initiating identity
  /// (F012-3 `identity_mismatch`) — the app has no session/refresh for this account yet.
  final String? completingEmail;
  final String? via;

  bool get isLinked => status == 'linked';
  bool get isPending => status == 'pending';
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
  })  : _store = JsonStore(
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
      return HouseholdInfo(deviceId: deviceId);
    });
  }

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
    final Map<String, dynamic> body = <String, dynamic>{
      'googleIdToken': googleIdToken,
      'deviceId': info.deviceId,
    };

    if (list.householdId != null) {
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

    final Map<String, dynamic> response = await _send('POST', '$_baseUrl/users/me/voice-list',
        body: body, bearerToken: await _sessionTokenStore?.readSessionToken());
    final String householdId = response['householdId'] as String;

    if (list.householdId == null) {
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

  /// Registers a connect attempt with the server immediately before launching Amazon's authorize
  /// URL (contracts/link-status-api.md `POST /link-status`). The PKCE verifier is *not* sent — only
  /// the challenge (research.md §4).
  Future<void> createConnectAttempt({
    required String nonce,
    required String codeChallenge,
    required String deviceId,
    String? originatingListId,
    String? originatingListName,
    String? initiatingGoogleSubject,
  }) async {
    await _send('POST', '$_baseUrl/link-status', body: <String, dynamic>{
      'nonce': nonce,
      'codeChallenge': codeChallenge,
      'deviceId': deviceId,
      'originatingListId': originatingListId,
      'originatingListName': originatingListName,
      'initiatingGoogleSubject': initiatingGoogleSubject,
    });
  }

  /// Reads the outcome of a connect attempt — redirect-exchange when [code]/[codeVerifier] are
  /// present, resume-poll otherwise, or by-identity when only [googleIdToken] is given
  /// (contracts/link-status-api.md `POST /link-status/poll`). The PKCE verifier and the Google ID
  /// token travel in the JSON body, never the query string, so they are never captured in an
  /// access log / `Referer` / browser history (RFC 7636 §4.5, F5).
  Future<LinkStatusResult> linkStatus({
    String? nonce,
    String? code,
    String? codeVerifier,
    String? googleIdToken,
  }) async {
    // F012-1: bind the nonce-based poll to this device — the server consumes the attempt only when
    // OriginatingDeviceId matches, so a nonce leaked to another device can't be redeemed there.
    final String? deviceId = nonce == null ? null : (await read()).deviceId;
    final Map<String, dynamic> body = <String, dynamic>{
      if (nonce != null) 'nonce': nonce,
      if (code != null) 'code': code,
      if (codeVerifier != null) 'codeVerifier': codeVerifier,
      if (googleIdToken != null) 'googleIdToken': googleIdToken,
      if (deviceId != null) 'deviceId': deviceId,
    };
    try {
      final Map<String, dynamic> j = await _send('POST', '$_baseUrl/link-status/poll', body: body);
      // Default a missing status to 'pending', never 'linked' (F): an empty / partial 200 body must
      // not be treated as a completed link — that deletes the pending attempt and never retries.
      final String status = (j['status'] as String?) ?? 'pending';
      return LinkStatusResult(
        status: status,
        sessionToken: j['sessionToken'] as String?,
        voiceListSet: j['voiceListSet'] as String?,
        designationSkipped: j['designationSkipped'] as String?,
        identityChanged: (j['identityChanged'] as bool?) ?? false,
        previousGoogleSubject: j['previousGoogleSubject'] as String?,
        via: j['via'] as String?,
        voiceLinkStatus: status == 'linked' ? VoiceLinkStatus.fromJson(j) : null,
      );
    } on HouseholdRequestException catch (e) {
      if (e.statusCode == 409) {
        // F012-3: the completing account differs from the initiating one — the server refused to
        // mint a session token. Surface the details so the client shows the reconciliation card.
        try {
          final Map<String, dynamic> j = jsonDecode(e.body) as Map<String, dynamic>;
          return LinkStatusResult(
            status: 'identity_mismatch',
            identityChanged: true,
            previousGoogleSubject: j['previousGoogleSubject'] as String?,
            completingEmail: j['email'] as String?,
          );
        } catch (_) {
          return LinkStatusResult(status: 'identity_mismatch', identityChanged: true);
        }
      }
      final String mapped = switch (e.statusCode) {
        404 => 'unknown',
        410 => 'expired',
        400 => 'invalid_grant',
        _ => 'error',
      };
      return LinkStatusResult(status: mapped);
    }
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
        'createdAt': item.createdAt.toUtc().toIso8601String(),
        'updatedAt': item.updatedAt.toUtc().toIso8601String(),
      };

  Map<String, dynamic> _categoryDto(Category c, List<String> categoryOrder) => <String, dynamic>{
        'id': c.id,
        'name': c.name,
        'displayOrder': categoryOrder.contains(c.id) ? categoryOrder.indexOf(c.id) : categoryOrder.length,
        'isSystemDefault': c.isSystemDefault,
      };

  Future<Map<String, dynamic>> _send(String method, String url, {Map<String, dynamic>? body, String? bearerToken}) async {
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request =
          await httpClient.openUrl(method, Uri.parse(url)).timeout(const Duration(seconds: 10));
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

/// A non-2xx response from a user-voice-list-api.md endpoint.
class HouseholdRequestException implements Exception {
  HouseholdRequestException({required this.statusCode, required this.body});
  final int statusCode;
  final String body;

  @override
  String toString() => 'HouseholdRequestException($statusCode): $body';
}
