import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:signalr_netcore/signalr_client.dart';

import '../models/shopping_item.dart';
import 'api_config.dart';
import 'shopping_list_repository.dart';

/// Thin wrapper around `signalr_netcore`'s `HubConnection`, connected only
/// once a list is shared (contracts/shopping-hub.md). Incoming
/// `ItemAdded`/`ItemUpdated`/`ItemDeleted` pushes are already-confirmed
/// remote changes — they're applied directly to the local `JsonStore`-backed
/// list, bypassing the outbox entirely (User Story 3).
class ShoppingHubClient {
  ShoppingHubClient({
    required ShoppingListRepository shoppingListRepository,
    String baseUrl = apiBaseUrl,
    Duration flushFallbackInterval = const Duration(seconds: 30),
  })  : _shoppingListRepository = shoppingListRepository,
        _baseUrl = baseUrl,
        _flushFallbackInterval = flushFallbackInterval;

  final ShoppingListRepository _shoppingListRepository;
  final String _baseUrl;
  final Duration _flushFallbackInterval;
  HubConnection? _connection;
  Timer? _flushFallbackTimer;

  /// Fired on initial connect, every reconnect, and every
  /// [_flushFallbackInterval] tick while connected — the trigger
  /// `HouseholdSyncService` uses to flush queued outbox mutations
  /// (research.md §9). The periodic tick covers the case where the HTTP
  /// mutation endpoints are reachable but the hub connection itself hasn't
  /// recovered yet.
  void Function()? onConnected;

  String buildUrl({required String householdId, required String deviceId}) =>
      '$_baseUrl/hubs/shopping?householdId=$householdId&deviceId=$deviceId';

  Future<void> connect({required String householdId, required String deviceId}) async {
    final HubConnection connection = HubConnectionBuilder()
        .withUrl(buildUrl(householdId: householdId, deviceId: deviceId))
        .withAutomaticReconnect()
        .build();

    connection.on('ItemAdded', handleItemAdded);
    connection.on('ItemUpdated', handleItemUpdated);
    connection.on('ItemDeleted', handleItemDeleted);
    connection.onreconnected(({String? connectionId}) => onConnected?.call());

    _connection = connection;
    await connection.start();
    onConnected?.call();
    startFlushFallbackTimer();
  }

  Future<void> disconnect() async {
    stopFlushFallbackTimer();
    await _connection?.stop();
    _connection = null;
  }

  @visibleForTesting
  void startFlushFallbackTimer() {
    _flushFallbackTimer?.cancel();
    _flushFallbackTimer = Timer.periodic(_flushFallbackInterval, (_) => onConnected?.call());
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
    return _shoppingListRepository.applyRemoteDelete(id);
  }

  Future<void> _applyUpsert(List<Object?>? arguments) {
    final Map<String, dynamic> map = Map<String, dynamic>.from(arguments![0] as Map);
    return _shoppingListRepository.applyRemote(ShoppingItem.fromJson(map));
  }
}
