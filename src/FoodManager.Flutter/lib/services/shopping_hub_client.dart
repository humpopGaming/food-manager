import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:signalr_netcore/signalr_client.dart';

import '../models/shopping_item.dart';
import 'api_config.dart';
import 'list_repository.dart';
import 'shopping_list_repository.dart';

/// Thin wrapper around `signalr_netcore`'s `HubConnection`. Sharing is
/// per-list now (spec 006), so this is connected/disconnected per opened
/// list rather than once, device-wide, at app launch: whoever opens a
/// shared `ShoppingListPage` calls [connect] (passing that list's own
/// [ShoppingListRepository]) and [disconnect] when leaving it. Incoming
/// `ItemAdded`/`ItemUpdated`/`ItemDeleted` pushes are already-confirmed
/// remote changes — they're applied directly to the local `JsonStore`-backed
/// list, bypassing the outbox entirely (User Story 3).
class ShoppingHubClient {
  ShoppingHubClient({
    String baseUrl = apiBaseUrl,
    Duration flushFallbackInterval = const Duration(seconds: 30),
  })  : _baseUrl = baseUrl,
        _flushFallbackInterval = flushFallbackInterval;

  final String _baseUrl;
  final Duration _flushFallbackInterval;
  HubConnection? _connection;
  Timer? _flushFallbackTimer;
  ShoppingListRepository? _shoppingListRepository;
  ListRepository? _listRepository;
  String? _householdId;

  /// Fired on initial connect, every reconnect, and every
  /// [_flushFallbackInterval] tick while connected — the trigger
  /// `HouseholdSyncService` uses to flush queued outbox mutations
  /// (research.md §9) and reconcile local state against the server's
  /// authoritative item list (`HouseholdSyncService.reconcile`, since the hub
  /// itself pushes no snapshot on connect). The periodic tick covers the case
  /// where the HTTP endpoints are reachable but the hub connection itself
  /// hasn't recovered yet. `householdId`/`repository` are null when fired
  /// before a real [connect] call has ever set them (e.g. a test driving the
  /// flush-fallback timer directly) — callers that need the household
  /// context should no-op in that case, same as [flush]'s existing "nice to
  /// have" posture.
  void Function(String? householdId, ShoppingListRepository? repository)? onConnected;

  /// Fired once an incoming `ListDeleted` push has been applied locally —
  /// lets whoever is showing the now-deleted list navigate back to
  /// `ListsHomePage` (contracts §5).
  void Function()? onListDeleted;

  /// Fired once `HouseholdSyncService.reconcile` (triggered from
  /// [onConnected]) has finished writing the server's authoritative item
  /// list to disk. `updateItems`/`saveAll` are pure disk I/O with no
  /// reactive layer (no `ChangeNotifier`/`Stream`), so a page already showing
  /// this list has no other way to learn its in-memory `_allItems` is now
  /// stale — this is the hook `ShoppingListPage` uses to call `_load()`
  /// again, same pattern as [onListDeleted].
  void Function()? onReconciled;

  String buildUrl({required String householdId, required String deviceId}) =>
      '$_baseUrl/hubs/shopping?householdId=$householdId&deviceId=$deviceId';

  Future<void> connect({
    required String householdId,
    required String deviceId,
    required ShoppingListRepository shoppingListRepository,
    required ListRepository listRepository,
  }) async {
    _shoppingListRepository = shoppingListRepository;
    _listRepository = listRepository;
    _householdId = householdId;
    final HubConnection connection = HubConnectionBuilder()
        .withUrl(buildUrl(householdId: householdId, deviceId: deviceId))
        .withAutomaticReconnect()
        .build();

    connection.on('ItemAdded', handleItemAdded);
    connection.on('ItemUpdated', handleItemUpdated);
    connection.on('ItemDeleted', handleItemDeleted);
    connection.on('ListRenamed', handleListRenamed);
    connection.on('ListDeleted', handleListDeleted);
    connection.onreconnected(({String? connectionId}) => onConnected?.call(_householdId, _shoppingListRepository));

    _connection = connection;
    await connection.start();
    onConnected?.call(_householdId, _shoppingListRepository);
    startFlushFallbackTimer();
  }

  /// Attaches [repository] without opening a real connection — lets unit
  /// tests exercise [handleItemAdded]/[handleItemUpdated]/[handleItemDeleted]
  /// directly, the same way `connect()` would before a real hub handshake.
  /// [listRepository]/[householdId] are only needed by tests exercising
  /// [handleListRenamed]/[handleListDeleted].
  @visibleForTesting
  void attachForTesting(
    ShoppingListRepository repository, {
    ListRepository? listRepository,
    String? householdId,
  }) {
    _shoppingListRepository = repository;
    _listRepository = listRepository;
    _householdId = householdId;
  }

  Future<void> disconnect() async {
    stopFlushFallbackTimer();
    await _connection?.stop();
    _connection = null;
    _shoppingListRepository = null;
    _listRepository = null;
    _householdId = null;
  }

  @visibleForTesting
  void startFlushFallbackTimer() {
    _flushFallbackTimer?.cancel();
    _flushFallbackTimer =
        Timer.periodic(_flushFallbackInterval, (_) => onConnected?.call(_householdId, _shoppingListRepository));
  }

  @visibleForTesting
  void stopFlushFallbackTimer() {
    _flushFallbackTimer?.cancel();
    _flushFallbackTimer = null;
  }

  @visibleForTesting
  Future<void> handleItemAdded(List<Object?>? arguments) => _applyUpsert(arguments);

  @visibleForTesting
  Future<void> handleItemUpdated(List<Object?>? arguments) => _applyUpsert(arguments);

  @visibleForTesting
  Future<void> handleItemDeleted(List<Object?>? arguments) {
    final String id = arguments![0] as String;
    return _shoppingListRepository!.applyRemoteDelete(id);
  }

  @visibleForTesting
  Future<void> handleListRenamed(List<Object?>? arguments) {
    final String name = arguments![0] as String;
    return _listRepository!.applyRemoteRename(_householdId!, name);
  }

  @visibleForTesting
  Future<void> handleListDeleted(List<Object?>? arguments) async {
    await _listRepository!.applyRemoteDelete(_householdId!);
    onListDeleted?.call();
  }

  Future<void> _applyUpsert(List<Object?>? arguments) {
    final Map<String, dynamic> map = Map<String, dynamic>.from(arguments![0] as Map);
    return _shoppingListRepository!.applyRemote(ShoppingItem.fromJson(map));
  }
}
