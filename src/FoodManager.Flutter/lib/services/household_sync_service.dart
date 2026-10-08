import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../models/household_info.dart';
import '../models/outbox_record.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import 'api_config.dart';
import 'api_problem.dart';
import 'error_reporting_service.dart' show ErrorReporter;
import 'household_repository.dart';
import 'list_repository.dart';
import 'outbox_repository.dart';
import 'shopping_list_repository.dart';

const String _devHost = '10.0.2.2';

const String typeAdd = 'shopping-item-add';
const String typeUpdate = 'shopping-item-update';
const String typeDelete = 'shopping-item-delete';
const String typeListRename = 'list-rename';
const String typeListDelete = 'list-delete';

/// Enqueues shopping-list mutations into 004's `OutboxRepository` (new record
/// types only — data-model.md Outbox Entry) and flushes them against
/// contracts/household-list-sync.md's endpoints in queue order, on a poll
/// (`shopping_list_page.dart`: page open, periodic timer, app resume,
/// pull-to-refresh). Enqueueing never touches the network — it is always a
/// pure local write, so a mutation made while offline behaves identically to
/// one made online.
///
/// Sharing is per-list now (spec 006) — every enqueue method takes the
/// specific list's `householdId` explicitly (from the caller's list
/// context) rather than reading a single device-wide value.
class HouseholdSyncService {
  HouseholdSyncService({
    required OutboxRepository outboxRepository,
    required HouseholdRepository householdRepository,
    required ListRepository listRepository,
    String baseUrl = apiBaseUrl,
    ErrorReporter? onError,
  })  : _onError = onError,
        _outboxRepository = outboxRepository,
        _householdRepository = householdRepository,
        _listRepository = listRepository,
        _baseUrl = baseUrl;

  final OutboxRepository _outboxRepository;
  final HouseholdRepository _householdRepository;
  final ErrorReporter? _onError;
  final ListRepository _listRepository;
  final String _baseUrl;

  Future<void> enqueueAdd(String householdId, ShoppingItem item) async {
    final HouseholdInfo info = await _householdRepository.read();
    await _outboxRepository.enqueue(typeAdd, <String, dynamic>{
      'householdId': householdId,
      'deviceId': info.deviceId,
      'item': <String, dynamic>{
        'id': item.id,
        'name': item.name,
        'quantity': item.quantity,
        'unit': item.unit,
        'categoryId': item.categoryId,
        'source': item.source == ItemSource.manual ? 'Manual' : 'Voice',
      },
    });
  }

  Future<void> enqueueUpdate(String householdId, ShoppingItem item) async {
    final HouseholdInfo info = await _householdRepository.read();
    await _outboxRepository.enqueue(typeUpdate, <String, dynamic>{
      'householdId': householdId,
      'deviceId': info.deviceId,
      'item': <String, dynamic>{
        'id': item.id,
        'name': item.name,
        'quantity': item.quantity,
        'unit': item.unit,
        'categoryId': item.categoryId,
        'note': item.note,
        'isPurchased': item.isPurchased,
        'isStruck': item.isStruck,
        'checkedAt': item.checkedAt?.toUtc().toIso8601String(),
      },
    });
  }

  Future<void> enqueueDelete(String householdId, String itemId) async {
    final HouseholdInfo info = await _householdRepository.read();
    await _outboxRepository.enqueue(typeDelete, <String, dynamic>{
      'householdId': householdId,
      'deviceId': info.deviceId,
      'itemId': itemId,
    });
  }

  /// Enqueues a list rename for [householdId] — any member may call this
  /// (contracts §2/§6).
  ///
  /// Unlike item-level mutations (flushed by whichever poll trigger is next
  /// due for the open list), a rename/delete from Lists Home isn't shown on
  /// any currently-polling page, so nothing would otherwise flush this —
  /// [flush] is called immediately here (bug #1, 2026-09-26 QA pass). A
  /// failed flush (offline, server error) just leaves the record queued for
  /// the next flush trigger — same at-least-once contract as [flush] itself.
  Future<void> enqueueRename(String householdId, String name) async {
    final HouseholdInfo info = await _householdRepository.read();
    await _outboxRepository.enqueue(typeListRename, <String, dynamic>{
      'householdId': householdId,
      'deviceId': info.deviceId,
      'name': name,
    });
    await flush();
  }

  /// Enqueues a list delete for [householdId] — only ever enqueued by the
  /// owning device (contracts §3/§6). Named distinctly from [enqueueDelete]
  /// (item-level) since Dart has no method overloading.
  ///
  /// See [enqueueRename] for why this flushes immediately rather than
  /// waiting for a poll trigger that will never happen (bug #1).
  Future<void> enqueueListDelete(String householdId) async {
    final HouseholdInfo info = await _householdRepository.read();
    await _outboxRepository.enqueue(typeListDelete, <String, dynamic>{
      'householdId': householdId,
      'deviceId': info.deviceId,
    });
    await flush();
  }

  /// Drops every queued shopping-sync record for [householdId] (spec 020). Used when the list is
  /// detached from its household (account deletion): [flush] never acks a non-2xx answer, so
  /// records for a household that no longer exists or that this device has left would otherwise
  /// retry forever. Other households' records and other outbox users' records are untouched.
  Future<void> discardPendingFor(String householdId) async {
    final List<OutboxRecord> records = await _outboxRepository.list();
    for (final OutboxRecord record in records) {
      final bool isSync = record.type == typeAdd ||
          record.type == typeUpdate ||
          record.type == typeDelete ||
          record.type == typeListRename ||
          record.type == typeListDelete;
      if (isSync && record.payload['householdId'] == householdId) {
        await _outboxRepository.ack(record.id);
      }
    }
  }

  /// Sends every queued shopping-sync record to the server in queue order,
  /// removing only the ones the server confirms it received (at-least-once,
  /// matching 004's `ErrorReportingService.flush()`). Records belonging to
  /// other outbox users (e.g. `client-error`) are left untouched.
  Future<void> flush() async {
    final List<OutboxRecord> records = await _outboxRepository.list();
    for (final OutboxRecord record in records) {
      if (record.type != typeAdd &&
          record.type != typeUpdate &&
          record.type != typeDelete &&
          record.type != typeListRename &&
          record.type != typeListDelete) {
        continue;
      }
      final bool delivered = await _send(record);
      if (delivered) {
        await _outboxRepository.ack(record.id);
      }
    }
  }

  /// Fetches [householdId]'s current, authoritative item list and replaces
  /// [repository]'s local state with it (see `HouseholdItemsController.GetItems`).
  /// Called from `AppServices.syncListWithServer`, polled from
  /// `shopping_list_page.dart` (on open, on a timer, on app resume, on
  /// pull-to-refresh) so this device recovers any change made by another
  /// party (another device, or Alexa via `AlexaController`) since its last
  /// poll — there is no live push (the SignalR hub this used to run from
  /// could never actually connect against the AWS Lambda + HTTP API Gateway
  /// backend, found 2026-09-29). Silently does nothing on failure — same
  /// "nice to have, not a hard dependency" posture as polling itself — EXCEPT
  /// a `403` (this device is no longer a member — e.g. the owner removed it,
  /// spec 016 FR-006), which is distinguished from a mere network hiccup: the
  /// local list is dropped immediately — and EXCEPT the server's own "Household
  /// not found." (404): the shared copy no longer exists (carried over from
  /// another server on an update, restored from an older backup, or deleted by
  /// its owner), which no amount of retrying can fix, so the link is dealt with
  /// at once (see [ReconcileResult.unlinked] / [ReconcileResult.sharedListGone]).
  /// The returned [ReconcileResult] tells the caller what happened, so it can
  /// fire whatever UI hook applies (e.g. popping an open `ShoppingListPage`).
  Future<ReconcileResult> reconcile(String householdId, ShoppingListRepository repository) async {
    final _FetchItemsResult result = await _fetchItems(householdId);
    if (result.items != null) {
      await repository.saveAll(result.items!);
    } else if (result.accessRevoked) {
      await _listRepository.applyRemoteDelete(householdId);
      return ReconcileResult.accessRevoked;
    } else if (result.householdGone) {
      return _handleHouseholdGone(householdId);
    }
    return ReconcileResult.none;
  }

  /// The server has no record of [householdId]. Whatever was queued for it can never be
  /// delivered, so it is dropped. A list this device only joined has nothing left to show and is
  /// removed; a list this device owns (or whose owner is not on record, which cannot be shown to
  /// be someone else's) is the user's own data and is kept as a personal list.
  Future<ReconcileResult> _handleHouseholdGone(String householdId) async {
    final String deviceId = (await _householdRepository.read()).deviceId;
    final List<ShoppingList> lists = await _listRepository.getAllOrdered();
    final ShoppingList? list = lists.where((ShoppingList l) => l.householdId == householdId).firstOrNull;
    await discardPendingFor(householdId);
    if (list == null) return ReconcileResult.none;

    final bool onlyJoined = list.ownerDeviceId != null && list.ownerDeviceId != deviceId;
    if (onlyJoined) {
      await _listRepository.applyRemoteDelete(householdId);
      return ReconcileResult.sharedListGone;
    }
    await _listRepository.setHouseholdId(list.id, null, null);
    return ReconcileResult.unlinked;
  }

  Future<_FetchItemsResult> _fetchItems(String householdId) async {
    final HouseholdInfo info = await _householdRepository.read();
    final Uri uri = Uri.parse('$_baseUrl/households/$householdId/items')
        .replace(queryParameters: <String, String>{'deviceId': info.deviceId});

    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request = await httpClient.getUrl(uri).timeout(const Duration(seconds: 10));
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final String errorBody = await utf8.decoder.bind(response).join();
        if (response.statusCode >= 500) {
          _onError?.call(StateError('HTTP ${response.statusCode} from fetch items'), StackTrace.current, 'household_sync.fetch_items');
        }
        return _FetchItemsResult(
          items: null,
          accessRevoked: response.statusCode == 403,
          householdGone: isHouseholdNotFoundResponse(response.statusCode, errorBody),
        );
      }
      final String body = await utf8.decoder.bind(response).join();
      final List<dynamic> decoded = jsonDecode(body) as List<dynamic>;
      return _FetchItemsResult(
        items: decoded.map((dynamic e) => ShoppingItem.fromJson(e as Map<String, dynamic>)).toList(),
        accessRevoked: false,
      );
    } catch (error, stack) {
      _onError?.call(error, stack, 'household_sync.fetch_items');
      return const _FetchItemsResult(items: null, accessRevoked: false);
    } finally {
      httpClient.close(force: true);
    }
  }

  Future<bool> _send(OutboxRecord record) {
    final String householdId = record.payload['householdId'] as String;
    final String deviceId = record.payload['deviceId'] as String;

    switch (record.type) {
      case typeAdd:
        final Map<String, dynamic> item = record.payload['item'] as Map<String, dynamic>;
        return _request(
          'POST',
          '$_baseUrl/households/$householdId/items',
          <String, dynamic>{'deviceId': deviceId, ...item},
        );
      case typeUpdate:
        final Map<String, dynamic> item = record.payload['item'] as Map<String, dynamic>;
        final String itemId = item['id'] as String;
        return _request(
          'PUT',
          '$_baseUrl/households/$householdId/items/$itemId',
          <String, dynamic>{'deviceId': deviceId, ...item}..remove('id'),
        );
      case typeDelete:
        final String itemId = record.payload['itemId'] as String;
        return _request(
          'DELETE',
          '$_baseUrl/households/$householdId/items/$itemId',
          <String, dynamic>{'deviceId': deviceId},
        );
      case typeListRename:
        final String name = record.payload['name'] as String;
        return _request(
          'PATCH',
          '$_baseUrl/households/$householdId',
          <String, dynamic>{'deviceId': deviceId, 'name': name},
        );
      case typeListDelete:
        return _request(
          'DELETE',
          '$_baseUrl/households/$householdId?deviceId=${Uri.encodeQueryComponent(deviceId)}',
          <String, dynamic>{},
        );
      default:
        return Future<bool>.value(true);
    }
  }

  Future<bool> _request(String method, String url, Map<String, dynamic> body) async {
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request =
          await httpClient.openUrl(method, Uri.parse(url)).timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));

      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      await response.drain<void>();

      if (response.statusCode >= 500) {
        _onError?.call(StateError('HTTP ${response.statusCode} from $method'), StackTrace.current, 'household_sync.request');
      }
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (error, stack) {
      _onError?.call(error, stack, 'household_sync.request');
      return false;
    } finally {
      httpClient.close(force: true);
    }
  }
}

/// What [HouseholdSyncService.reconcile] did, so the page showing the list can react.
enum ReconcileResult {
  /// Nothing to report: the items were refreshed, or a failure that stays silent.
  none,

  /// `403` — this device is no longer a member; the list was dropped, silently (spec 016 FR-006).
  accessRevoked,

  /// The server has no such shared copy and this device only joined the list: it was removed.
  sharedListGone,

  /// The server has no such shared copy and this device owns the list: it is now a personal
  /// list on this phone, items kept.
  unlinked,
}

class _FetchItemsResult {
  const _FetchItemsResult({required this.items, required this.accessRevoked, this.householdGone = false});
  final List<ShoppingItem>? items;
  final bool accessRevoked;

  /// The server's own "Household not found." reply — see [isHouseholdNotFoundResponse].
  final bool householdGone;
}
