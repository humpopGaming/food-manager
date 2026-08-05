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

const String _devHost = '10.0.2.2';

/// The signed-in user's current Alexa-linking status (contracts/user-voice-list-api.md
/// `GET /users/me`).
class VoiceLinkStatus {
  VoiceLinkStatus({
    required this.email,
    required this.name,
    required this.designatedHouseholdId,
    required this.designatedListName,
    required this.alexaLinked,
  });

  final String email;
  final String name;
  final String? designatedHouseholdId;
  final String? designatedListName;
  final bool alexaLinked;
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
  })  : _store = JsonStore(
          fileName: 'household.json',
          seedAssetPath: 'assets/data/household.json',
        ),
        _listRepository = listRepository,
        _categoryRepository = categoryRepository,
        _baseUrl = baseUrl;

  static const Uuid _uuid = Uuid();

  final JsonStore _store;
  final ListRepository? _listRepository;
  final CategoryRepository? _categoryRepository;
  final String _baseUrl;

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

    final Map<String, dynamic> response = await _send('POST', '$_baseUrl/users/me/voice-list', body: body);
    final String householdId = response['householdId'] as String;

    if (list.householdId == null) {
      await _listRepository.setHouseholdId(listId, householdId, info.deviceId);
    }

    return householdId;
  }

  /// Reads the signed-in user's current Alexa-linking status.
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    final Uri uri = Uri.parse('$_baseUrl/users/me').replace(queryParameters: <String, String>{'googleIdToken': googleIdToken});
    final Map<String, dynamic> response = await _send('GET', uri.toString());
    return VoiceLinkStatus(
      email: response['email'] as String,
      name: response['name'] as String,
      designatedHouseholdId: response['designatedHouseholdId'] as String?,
      designatedListName: response['designatedListName'] as String?,
      alexaLinked: response['alexaLinked'] as bool,
    );
  }

  /// Disconnects the signed-in user's Alexa link (FR-008). Idempotent.
  Future<void> disconnectAlexa(String googleIdToken) async {
    await _send('DELETE', '$_baseUrl/users/me/alexa-link', body: <String, dynamic>{'googleIdToken': googleIdToken});
  }

  /// Unlinks whichever list is currently the Alexa voice list, without disconnecting the Alexa
  /// OAuth link itself (that's [disconnectAlexa]) — goes back to "linked, no list yet" (FR-016)
  /// rather than forcing a full reconnect. Idempotent.
  Future<void> unlinkVoiceList(String googleIdToken) async {
    await _send('DELETE', '$_baseUrl/users/me/voice-list', body: <String, dynamic>{'googleIdToken': googleIdToken});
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

  Future<Map<String, dynamic>> _send(String method, String url, {Map<String, dynamic>? body}) async {
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request =
          await httpClient.openUrl(method, Uri.parse(url)).timeout(const Duration(seconds: 10));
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
