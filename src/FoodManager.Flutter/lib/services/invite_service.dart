import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../models/category.dart';
import '../models/household_info.dart';
import '../models/shopping_item.dart';
import 'api_config.dart';
import 'category_repository.dart';
import 'household_repository.dart';
import 'shopping_list_repository.dart';

/// See `EventsClient` for why this app talks to the API via `dart:io`
/// `HttpClient` directly rather than adding `http`/`dio`.
const String _devHost = '10.0.2.2';

class InviteResult {
  InviteResult({required this.inviteCode, required this.expiresAt});

  final String inviteCode;
  final DateTime expiresAt;
}

class RedeemResult {
  RedeemResult({required this.householdId});
  final String householdId;
}

enum RedeemFailureReason { notFound, alreadyRedeemed, expired }

/// Thrown by [InviteService.redeemInvite] so the UI can show a distinct
/// message per [reason] (Acceptance Scenario 2.4).
class RedeemException implements Exception {
  RedeemException(this.reason);
  final RedeemFailureReason reason;
}

/// Calls `POST /households/invites` and `POST /invites/{code}/redeem`
/// (contracts/household-invites-api.md), owning the "replace local list"
/// flow on join (research.md §6).
class InviteService {
  InviteService({
    required HouseholdRepository householdRepository,
    required ShoppingListRepository shoppingListRepository,
    required CategoryRepository categoryRepository,
    String baseUrl = apiBaseUrl,
    this.onHouseholdEstablished,
  })  : _householdRepository = householdRepository,
        _shoppingListRepository = shoppingListRepository,
        _categoryRepository = categoryRepository,
        _baseUrl = baseUrl;

  final HouseholdRepository _householdRepository;
  final ShoppingListRepository _shoppingListRepository;
  final CategoryRepository _categoryRepository;
  final String _baseUrl;

  /// Called right after a `householdId` is first persisted — either by
  /// generating the first invite for this device's list or by redeeming
  /// another household's invite. Lets `AppServices` start the
  /// `ShoppingHubClient` connection at exactly the moment sharing begins
  /// (T036), without `InviteService` depending on the hub client directly.
  final void Function(String householdId)? onHouseholdEstablished;

  /// Generates a fresh invite. On the first call for this device (no
  /// household yet), also sends a snapshot of the device's current
  /// items/categories so the server can seed the new household — omitted on
  /// subsequent calls, when the household already exists.
  Future<InviteResult> generateInvite() async {
    final HouseholdInfo info = await _householdRepository.read();
    final Map<String, dynamic> body = <String, dynamic>{'deviceId': info.deviceId};

    if (info.householdId != null) {
      body['householdId'] = info.householdId;
    } else {
      final List<ShoppingItem> items = await _shoppingListRepository.getAll();
      final List<Category> categories = await _categoryRepository.getAllOrdered();
      final Map<String, String> categoryNames = <String, String>{
        for (final Category c in categories) c.id: c.name,
      };
      body['items'] = items.map((ShoppingItem i) => _itemDto(i, categoryNames)).toList();
      body['categories'] = categories.map(_categoryDto).toList();
    }

    final Map<String, dynamic> response = await _post('$_baseUrl/households/invites', body);
    final String householdId = response['householdId'] as String;
    await _householdRepository.setHouseholdId(householdId);
    onHouseholdEstablished?.call(householdId);

    return InviteResult(
      inviteCode: response['inviteCode'] as String,
      expiresAt: DateTime.parse(response['expiresAt'] as String),
    );
  }

  /// Redeems [code]. On success, **replaces** local list/category state with
  /// the household's snapshot (research.md §6 — destructive to whatever was
  /// previously on this device) and persists the returned `householdId`. On
  /// failure, throws [RedeemException] with a reason distinguishing "not
  /// found" from "already used"/"expired" (Acceptance Scenario 2.4), leaving
  /// local state untouched.
  Future<RedeemResult> redeemInvite(String code) async {
    final HouseholdInfo info = await _householdRepository.read();

    late final Map<String, dynamic> response;
    try {
      response = await _post('$_baseUrl/invites/$code/redeem', <String, dynamic>{'deviceId': info.deviceId});
    } on InviteRequestException catch (e) {
      if (e.statusCode == 404) {
        throw RedeemException(RedeemFailureReason.notFound);
      }
      if (e.statusCode == 409) {
        final Map<String, dynamic> problem = e.body.isEmpty ? <String, dynamic>{} : jsonDecode(e.body) as Map<String, dynamic>;
        throw RedeemException(
          problem['reason'] == 'expired' ? RedeemFailureReason.expired : RedeemFailureReason.alreadyRedeemed,
        );
      }
      rethrow;
    }

    final String householdId = response['householdId'] as String;
    final List<ShoppingItem> items = (response['items'] as List<dynamic>)
        .map((dynamic e) => ShoppingItem.fromJson(e as Map<String, dynamic>))
        .toList();
    // CategoryDto (server) has no createdAt (see FoodManager.Shared.Dtos.CategoryDto) —
    // synthesize one rather than reusing Category.fromJson, which requires it for the
    // local-storage round-trip shape.
    final List<Category> categories = (response['categories'] as List<dynamic>).map((dynamic e) {
      final Map<String, dynamic> map = e as Map<String, dynamic>;
      return Category(
        id: map['id'] as String,
        name: map['name'] as String,
        displayOrder: (map['displayOrder'] as num).toInt(),
        isSystemDefault: map['isSystemDefault'] as bool? ?? false,
        createdAt: DateTime.now().toUtc(),
      );
    }).toList();

    await _shoppingListRepository.saveAll(items);
    await _categoryRepository.replaceAll(categories);
    await _householdRepository.setHouseholdId(householdId);
    onHouseholdEstablished?.call(householdId);

    return RedeemResult(householdId: householdId);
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

  Map<String, dynamic> _categoryDto(Category c) => <String, dynamic>{
        'id': c.id,
        'name': c.name,
        'displayOrder': c.displayOrder,
        'isSystemDefault': c.isSystemDefault,
      };

  Future<Map<String, dynamic>> _post(String url, Map<String, dynamic> body) async {
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request =
          await httpClient.postUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));

      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      final String responseBody = await utf8.decoder.bind(response).join();

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw InviteRequestException(statusCode: response.statusCode, body: responseBody);
      }
      return jsonDecode(responseBody) as Map<String, dynamic>;
    } finally {
      httpClient.close(force: true);
    }
  }
}

/// A non-2xx response from a household-invites-api.md endpoint. [statusCode]
/// and [body] let callers distinguish 404 ("not found") from 409 ("already
/// used"/"expired", carried in the problem-details `reason` field).
class InviteRequestException implements Exception {
  InviteRequestException({required this.statusCode, required this.body});
  final int statusCode;
  final String body;
}
