import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../models/category.dart';
import '../models/household_info.dart';
import '../models/shopping_item.dart';
import '../design/tokens/list_swatches.dart' show fmDefaultListSwatch;
import '../models/shopping_list.dart';
import 'api_config.dart';
import 'category_repository.dart';
import 'household_repository.dart';
import 'list_repository.dart';

/// See `EventsClient` for why this app talks to the API via `dart:io`
/// `HttpClient` directly rather than adding `http`/`dio`.
const String _devHost = '10.0.2.2';

class InviteResult {
  InviteResult({required this.inviteCode, required this.expiresAt});

  final String inviteCode;
  final DateTime expiresAt;
}

class RedeemResult {
  RedeemResult({required this.householdId, required this.listId});
  final String householdId;
  final String listId;
}

enum RedeemFailureReason { notFound, alreadyRedeemed, expired, tooManyTries }

/// Thrown by [InviteService.redeemInvite] so the UI can show a distinct
/// message per [reason] (Acceptance Scenario 2.4).
/// What the person is told when a code cannot be redeemed (Settings and the invite-link sheet).
String redeemFailureMessage(RedeemFailureReason reason) {
  switch (reason) {
    case RedeemFailureReason.alreadyRedeemed:
      return 'That code has already been used.';
    case RedeemFailureReason.expired:
      return 'That code has expired.';
    case RedeemFailureReason.notFound:
      return "We couldn't find that code. Check it and try again.";
    case RedeemFailureReason.tooManyTries:
      return 'Too many codes tried. Please wait an hour, then try again.';
  }
}

class RedeemException implements Exception {
  RedeemException(this.reason);
  final RedeemFailureReason reason;
}

/// Calls `POST /households/invites` and `POST /invites/{code}/redeem`
/// (contracts/household-list-sync.md), scoped to one specific Shopping List
/// per invocation rather than the whole device (FR-013) — sharing seeds a
/// household from that one list's items/categories; joining appends a brand
/// new list to Lists Home rather than replacing local state (research.md §6
/// correction).
class InviteService {
  InviteService({
    required HouseholdRepository householdRepository,
    required ListRepository listRepository,
    required CategoryRepository categoryRepository,
    String baseUrl = apiBaseUrl,
    this.onHouseholdEstablished,
    this.sendPending,
    this.onJoined,
  })  : _householdRepository = householdRepository,
        _listRepository = listRepository,
        _categoryRepository = categoryRepository,
        _baseUrl = baseUrl;

  final HouseholdRepository _householdRepository;
  final ListRepository _listRepository;
  final CategoryRepository _categoryRepository;
  final String _baseUrl;

  /// Called right after a `householdId` is first persisted onto a list —
  /// either by generating the first invite for that list or by redeeming
  /// another household's invite.
  final void Function(String householdId)? onHouseholdEstablished;

  /// Sends queued changes before joining, so a leave made earlier cannot arrive after this join.
  final Future<void> Function()? sendPending;

  /// Called once a redeem has made this phone a member of [householdId] again or for the first time.
  final Future<void> Function(String householdId)? onJoined;

  /// Generates a fresh invite for the list identified by [listId], labeled
  /// [inviteeLabel] for whoever redeems it (always required, FR-029). On the
  /// first call for that list (no household yet), also sends the list's
  /// current `name` plus a snapshot of its current items/categories so the
  /// server can seed the new household — the name/snapshot are omitted on
  /// subsequent calls, when the household already exists.
  ///
  /// If the list points at a household the server no longer has (404 — it
  /// was deleted, or the list was shared while the other environment's build
  /// was installed), the list is shared afresh as a new household instead of
  /// failing on every attempt.
  Future<InviteResult> generateInvite(String listId, String inviteeLabel) async {
    final HouseholdInfo info = await _householdRepository.read();
    final ShoppingList list = await _listRepository.getById(listId);

    Map<String, dynamic> response;
    if (list.householdId != null) {
      try {
        response = await _post('$_baseUrl/households/invites', <String, dynamic>{
          'deviceId': info.deviceId,
          'inviteeLabel': inviteeLabel,
          'householdId': list.householdId,
          ..._badgeColours(list),
        });
      } on InviteRequestException catch (e) {
        if (e.statusCode != HttpStatus.notFound) rethrow;
        response = await _post('$_baseUrl/households/invites', await _firstShareBody(list, info, inviteeLabel));
      }
    } else {
      response = await _post('$_baseUrl/households/invites', await _firstShareBody(list, info, inviteeLabel));
    }
    final String householdId = response['householdId'] as String;
    // Generating an invite is, by definition, the sharing action — this
    // device becomes that list's owner (FR-020).
    await _listRepository.setHouseholdId(listId, householdId, info.deviceId);
    onHouseholdEstablished?.call(householdId);

    return InviteResult(
      inviteCode: response['inviteCode'] as String,
      expiresAt: DateTime.parse(response['expiresAt'] as String),
    );
  }

  /// Redeems [code]. On success, creates a **new** Shopping List from the
  /// household's snapshot and appends it to Lists Home, alongside whatever
  /// lists already exist on this device — never replacing them (research.md
  /// §6 correction to 005's original device-wide replace behavior). Incoming
  /// categories are merged into the local global set by name rather than
  /// replacing it outright, since Categories remain shared across every
  /// local list (FR-011) and a join must not disturb lists this device
  /// already has. On failure, throws [RedeemException] with a reason
  /// distinguishing "not found" from "already used"/"expired" (Acceptance
  /// Scenario 2.4), leaving local state untouched.
  Future<RedeemResult> redeemInvite(String code) async {
    await sendPending?.call();
    final HouseholdInfo info = await _householdRepository.read();

    late final Map<String, dynamic> response;
    try {
      response = await _post('$_baseUrl/invites/$code/redeem', <String, dynamic>{'deviceId': info.deviceId});
    } on InviteRequestException catch (e) {
      if (e.statusCode == 404) {
        throw RedeemException(RedeemFailureReason.notFound);
      }
      if (e.statusCode == 429) {
        throw RedeemException(RedeemFailureReason.tooManyTries);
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
    await onJoined?.call(householdId);
    final Map<String, String> remoteIdToLocalId = await _mergeRemoteCategories(
      (response['categories'] as List<dynamic>).cast<Map<String, dynamic>>(),
    );
    final List<ShoppingItem> items = (response['items'] as List<dynamic>).map((dynamic e) {
      final ShoppingItem item = ShoppingItem.fromJson(e as Map<String, dynamic>);
      item.categoryId = remoteIdToLocalId[item.categoryId] ?? kUncategorizedId;
      return item;
    }).toList();

    final String name = response['name'] as String;
    // The server names the owner by member id, never device id; all this
    // device needs is that the list isn't its own.
    final String ownerDeviceId = response['ownerMemberId'] as String? ?? '';
    final ShoppingList created = await _listRepository.create(name);
    await _listRepository.updateItems<void>(created.id, (List<ShoppingItem> existing) async {
      existing.addAll(items);
    });
    await _listRepository.setHouseholdId(created.id, householdId, ownerDeviceId);
    // The sharer's colours are only the starting point: from here each device keeps its own.
    final String? badgeColor = response['badgeColor'] as String?;
    if (badgeColor != null) {
      await _listRepository.updateAppearance(
        created.id,
        color: badgeColor,
        textColor: response['badgeTextColor'] as String?,
        outlineColor: response['badgeOutlineColor'] as String?,
      );
    }
    onHouseholdEstablished?.call(householdId);

    return RedeemResult(householdId: householdId, listId: created.id);
  }

  /// Merges [remoteCategories] into the local global category set by
  /// case-insensitive name match, creating any that don't already exist
  /// locally. Returns a map from each remote category id to its local
  /// equivalent's id, for remapping incoming items' `categoryId`.
  Future<Map<String, String>> _mergeRemoteCategories(List<Map<String, dynamic>> remoteCategories) async {
    final List<Category> localCategories = await _categoryRepository.getAll();
    final Map<String, String> remoteIdToLocalId = <String, String>{};
    for (final Map<String, dynamic> remote in remoteCategories) {
      final String remoteId = remote['id'] as String;
      final String remoteName = remote['name'] as String;
      Category? existing;
      for (final Category c in localCategories) {
        if (c.name.toLowerCase() == remoteName.toLowerCase()) {
          existing = c;
          break;
        }
      }
      if (existing != null) {
        remoteIdToLocalId[remoteId] = existing.id;
      } else {
        final Category created = await _categoryRepository.add(
          Category(
            id: '',
            name: remoteName,
            isSystemDefault: remote['isSystemDefault'] as bool? ?? false,
            createdAt: DateTime.now().toUtc(),
          ),
        );
        remoteIdToLocalId[remoteId] = created.id;
        localCategories.add(created);
      }
    }
    return remoteIdToLocalId;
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

  /// The server's per-household storage still keys each category by a flat
  /// `displayOrder` int (unchanged there — see `CategoryDto`/
  /// `HouseholdShoppingDataFactory`); derive it from this specific list's own
  /// `categoryOrder` now that the client no longer tracks a flat order.
  /// The body that creates a household for [list]: its name plus a snapshot of
  /// its current items/categories so the server can seed it.
  Future<Map<String, dynamic>> _firstShareBody(ShoppingList list, HouseholdInfo info, String inviteeLabel) async {
    final List<Category> categories = await _categoryRepository.getAll();
    final Map<String, String> categoryNames = <String, String>{
      for (final Category c in categories) c.id: c.name,
    };
    return <String, dynamic>{
      'deviceId': info.deviceId,
      'inviteeLabel': inviteeLabel,
      'name': list.name,
      'items': list.items.map((ShoppingItem i) => _itemDto(i, categoryNames)).toList(),
      'categories': categories.map((Category c) => _categoryDto(c, list.categoryOrder)).toList(),
      ..._badgeColours(list),
    };
  }

  Map<String, dynamic> _badgeColours(ShoppingList list) => <String, dynamic>{
        'badgeColor': list.color ?? fmDefaultListSwatch.id,
        'badgeTextColor': list.textColor,
        'badgeOutlineColor': list.outlineColor,
      };

  Map<String, dynamic> _categoryDto(Category c, List<String> categoryOrder) => <String, dynamic>{
        'id': c.id,
        'name': c.name,
        'displayOrder': categoryOrder.contains(c.id) ? categoryOrder.indexOf(c.id) : categoryOrder.length,
        'isSystemDefault': c.isSystemDefault,
      };

  Future<Map<String, dynamic>> _post(String url, Map<String, dynamic> body) async {
    final HouseholdInfo info = await _householdRepository.read();
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request =
          await httpClient.postUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.headers.set(deviceSecretHeader, info.deviceSecret);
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

  @override
  String toString() => 'InviteRequestException($statusCode)';
}
