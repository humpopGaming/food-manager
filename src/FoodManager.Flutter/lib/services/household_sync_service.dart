import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../models/categorisation_suggestion.dart';
import '../models/category.dart';
import '../models/household_info.dart';
import '../models/outbox_record.dart';
import '../models/shopping_item.dart';
import 'api_config.dart';
import 'error_reporting_service.dart' show ErrorReporter;
import 'household_repository.dart';
import 'list_repository.dart';
import 'outbox_repository.dart';
import 'shopping_list_repository.dart';

const String _devHost = '10.0.2.2';

const String typeAdd = 'shopping-item-add';
const String typeUpdate = 'shopping-item-update';
const String typeDelete = 'shopping-item-delete';
const String typeCategorise = 'shopping-item-categorise';
const String typeListRename = 'list-rename';
const String typeListDelete = 'list-delete';
const String typeLeave = 'list-leave';

/// How fetching a shared list from the server went (see [HouseholdSyncService.reconcile]).
enum SyncOutcome {
  /// The server's Items are now the local ones.
  ok,

  /// Nothing changed, and trying again later may work (offline, server trouble).
  failed,

  /// The server no longer recognises this phone (401). Waiting will not fix it.
  rejected,

  /// This phone is no longer a member (403): the local list has been dropped.
  removed,
}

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
    Future<CategorisationResult> Function(String name)? suggestVoiceItem,
    Future<void> Function(String listId, ShoppingItem item, CategorisationResult result)? onVoiceItemSuggested,
  })  : _onError = onError,
        _suggestVoiceItem = suggestVoiceItem,
        _onVoiceItemSuggested = onVoiceItemSuggested,
        _outboxRepository = outboxRepository,
        _householdRepository = householdRepository,
        _listRepository = listRepository,
        _baseUrl = baseUrl;

  final OutboxRepository _outboxRepository;
  final HouseholdRepository _householdRepository;
  final ErrorReporter? _onError;

  /// Categorises a voice Item on-device, saying what decided it (spec 033).
  final Future<CategorisationResult> Function(String name)? _suggestVoiceItem;
  final Future<void> Function(String listId, ShoppingItem item, CategorisationResult result)? _onVoiceItemSuggested;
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
        // An Item can be added with these: one re-added by undoing a Delete keeps them.
        'note': item.note,
        'isPurchased': item.isPurchased,
        'isStruck': item.isStruck,
        'checkedAt': item.checkedAt?.toUtc().toIso8601String(),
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

  /// Queues "this phone has left [householdId]". Nothing is sent here: the caller takes the list off
  /// this phone first and then calls [flush], so leaving never waits on the network.
  Future<void> enqueueLeave(String householdId) async {
    final HouseholdInfo info = await _householdRepository.read();
    await _outboxRepository.enqueue(typeLeave, <String, dynamic>{
      'householdId': householdId,
      'deviceId': info.deviceId,
    });
  }

  /// Forgets a leave that has not been sent yet, because this phone has just joined that list again.
  Future<void> cancelPendingLeave(String householdId) async {
    for (final OutboxRecord record in await _outboxRepository.list()) {
      if (record.type == typeLeave && record.payload['householdId'] == householdId) {
        await _outboxRepository.ack(record.id);
      }
    }
  }

  /// Drops every queued shopping-sync record for [householdId] (spec 020). Used when the list is
  /// detached from its household (account deletion): [flush] never acks a non-2xx answer, so
  /// records for a household that no longer exists or that this device has left would otherwise
  /// retry forever. Other households' records and other outbox users' records are untouched.
  Future<void> discardPendingFor(String householdId) async {
    final List<OutboxRecord> records = await _outboxRepository.list();
    for (final OutboxRecord record in records) {
      final bool isSync = record.type == typeAdd ||
          record.type == typeCategorise ||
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
          record.type != typeCategorise &&
          record.type != typeUpdate &&
          record.type != typeDelete &&
          record.type != typeListRename &&
          record.type != typeListDelete &&
          record.type != typeLeave) {
        continue;
      }
      // A leave queued under an identity this phone has since replaced could never be accepted.
      if (record.type == typeLeave &&
          record.payload['deviceId'] != (await _householdRepository.read()).deviceId) {
        await _outboxRepository.ack(record.id);
        continue;
      }
      final bool delivered = await _send(record);
      if (delivered) {
        await _outboxRepository.ack(record.id);
        // Changes to a list this phone has left would be refused for ever.
        if (record.type == typeLeave) await discardPendingFor(record.payload['householdId'] as String);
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
  /// local list is dropped immediately ([SyncOutcome.removed]), and a `401`
  /// ([SyncOutcome.rejected], spec 036), which the caller shows on the list.
  Future<SyncOutcome> reconcile(String householdId, ShoppingListRepository repository) async {
    final _FetchItemsResult result = await _fetchItems(householdId);
    if (result.items != null) {
      await repository.saveAll(result.items!);
      return SyncOutcome.ok;
    }
    if (result.accessRevoked) {
      await _listRepository.applyRemoteDelete(householdId);
      return SyncOutcome.removed;
    }
    return result.rejected ? SyncOutcome.rejected : SyncOutcome.failed;
  }

  /// The server never picks a Category for a voice Item (#123): it arrives Uncategorised and is
  /// categorised here, on-device, like a typed one, then sent back so every member sees it. An unsure
  /// Item stays Uncategorised and nothing is sent.
  ///
  /// Separate from [reconcile] so the synced Items can be shown without waiting for the model or the
  /// network; [onCategorised] runs as each new Category is saved locally (so the caller never holds an
  /// out-of-date Item while the model works through the rest), before any of them is sent.
  Future<void> categoriseVoiceItems(
    String householdId,
    ShoppingListRepository repository, {
    Future<void> Function()? onCategorised,
  }) async {
    final Future<CategorisationResult> Function(String name)? suggest = _suggestVoiceItem;
    if (suggest == null) return;
    try {
      final List<ShoppingItem> waiting = (await repository.getAll())
          .where((ShoppingItem i) => i.source == ItemSource.voice && i.categoryId == kUncategorizedId)
          .toList();
      if (waiting.isEmpty) return;

      // Changes still waiting to be sent are newer than the local Items may be.
      final Map<String, String> queuedCategories = <String, String>{};
      final Set<String> userChanged = <String>{};
      for (final OutboxRecord record in await _outboxRepository.list()) {
        if (record.payload['householdId'] != householdId) continue;
        if (record.type == typeCategorise) {
          queuedCategories[record.payload['itemId'] as String] = record.payload['categoryId'] as String;
        } else if (record.type == typeUpdate) {
          userChanged.add((record.payload['item'] as Map<String, dynamic>)['id'] as String);
        } else if (record.type == typeDelete) {
          userChanged.add(record.payload['itemId'] as String);
        }
      }

      final HouseholdInfo info = await _householdRepository.read();
      bool changed = false;
      for (final ShoppingItem item in waiting) {
        if (userChanged.contains(item.id)) continue;
        final String? queued = queuedCategories[item.id];
        // Only a Category the app picks here is a suggestion; a queued one was recorded then.
        final CategorisationResult? suggestion = queued == null ? await suggest(item.name) : null;
        final String categoryId = queued ?? suggestion!.categoryId;
        if (categoryId != kUncategorizedId) {
          if (await repository.fileUncategorised(item.id, categoryId) == null) continue;
        }
        if (suggestion != null) await _onVoiceItemSuggested?.call(repository.listId, item, suggestion);
        if (categoryId == kUncategorizedId) continue;
        changed = true;
        if (queued == null) {
          await _outboxRepository.enqueue(typeCategorise, <String, dynamic>{
            'householdId': householdId,
            'deviceId': info.deviceId,
            'itemId': item.id,
            'name': item.name,
            'categoryId': categoryId,
          });
        }
        await onCategorised?.call();
      }
      if (changed) await flush();
    } catch (error, stack) {
      _onError?.call(error, stack, 'categorization.voice_item');
    }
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
      request.headers.set(deviceSecretHeader, info.deviceSecret);
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        // 401: the server didn't accept this device's secret. Not a network
        // problem, so it's reported, never shown as "offline".
        if (response.statusCode >= 500 || response.statusCode == 401) {
          _onError?.call(StateError('HTTP ${response.statusCode} from fetch items'), StackTrace.current, 'household_sync.fetch_items');
        }
        return _FetchItemsResult(
            items: null, accessRevoked: response.statusCode == 403, rejected: response.statusCode == 401);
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
      case typeCategorise:
        return _request(
          'POST',
          '$_baseUrl/households/$householdId/items/${record.payload['itemId']}/category',
          <String, dynamic>{
            'deviceId': deviceId,
            'name': record.payload['name'],
            'categoryId': record.payload['categoryId'],
          },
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
      case typeLeave:
        return _request(
          'DELETE',
          '$_baseUrl/households/$householdId/members/me?callerDeviceId=${Uri.encodeQueryComponent(deviceId)}',
          <String, dynamic>{},
          // Already off the list, or the list is gone: there is nothing left to tell.
          alsoDone: const <int>{403, 404},
        );
      default:
        return Future<bool>.value(true);
    }
  }

  Future<bool> _request(String method, String url, Map<String, dynamic> body, {Set<int> alsoDone = const <int>{}}) async {
    final HouseholdInfo info = await _householdRepository.read();
    final HttpClient httpClient = HttpClient();
    if (kDebugMode) {
      httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
    }
    try {
      final HttpClientRequest request =
          await httpClient.openUrl(method, Uri.parse(url)).timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.headers.set(deviceSecretHeader, info.deviceSecret);
      request.write(jsonEncode(body));

      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      await response.drain<void>();

      if (response.statusCode >= 500 || response.statusCode == 401) {
        _onError?.call(StateError('HTTP ${response.statusCode} from $method'), StackTrace.current, 'household_sync.request');
      }
      return (response.statusCode >= 200 && response.statusCode < 300) || alsoDone.contains(response.statusCode);
    } catch (error, stack) {
      _onError?.call(error, stack, 'household_sync.request');
      return false;
    } finally {
      httpClient.close(force: true);
    }
  }
}

class _FetchItemsResult {
  const _FetchItemsResult({required this.items, required this.accessRevoked, this.rejected = false});
  final List<ShoppingItem>? items;
  final bool accessRevoked;
  final bool rejected;
}
