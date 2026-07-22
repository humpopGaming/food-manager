import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/household_sync_service.dart';
import 'package:food_manager/services/outbox_repository.dart';
import 'package:food_manager/services/shopping_hub_client.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import '../test_support.dart';

ShoppingItem _localItem({required String id, required String name}) => ShoppingItem(
      id: id,
      name: name,
      categoryId: '00000000-0001-0001-0001-000000000000',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  test('buildUrl() includes householdId and deviceId as query parameters', () {
    final client = ShoppingHubClient(
      shoppingListRepository: ShoppingListRepository(),
      baseUrl: 'https://10.0.2.2:5001',
    );

    final url = client.buildUrl(householdId: 'house-1', deviceId: 'device-1');

    expect(url, contains('householdId=house-1'));
    expect(url, contains('deviceId=device-1'));
    expect(url, startsWith('https://10.0.2.2:5001/hubs/shopping'));
  });

  test('the periodic flush-fallback timer invokes onConnected repeatedly while running', () async {
    final client = ShoppingHubClient(
      shoppingListRepository: ShoppingListRepository(),
      baseUrl: 'https://x',
      flushFallbackInterval: const Duration(milliseconds: 10),
    );
    int callCount = 0;
    client.onConnected = () => callCount++;

    client.startFlushFallbackTimer();
    await Future<void>.delayed(const Duration(milliseconds: 55));
    client.stopFlushFallbackTimer();
    final int countAfterStop = callCount;
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(countAfterStop, greaterThanOrEqualTo(2));
    expect(callCount, countAfterStop); // no further ticks once stopped
  });

  test('an incoming ItemAdded event is applied directly to the local list, bypassing the outbox', () async {
    final shoppingListRepository = ShoppingListRepository();
    final client = ShoppingHubClient(shoppingListRepository: shoppingListRepository, baseUrl: 'https://x');

    await client.handleItemAdded(<Object?>[
      <String, dynamic>{
        'id': 'remote-1',
        'name': 'Remote Item',
        'quantity': 1.0,
        'unit': null,
        'categoryId': '00000000-0001-0001-0001-000000000000',
        'categoryName': 'Dairy',
        'source': 'Manual',
        'isPurchased': false,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      },
    ]);

    final items = await shoppingListRepository.getAll();
    expect(items.any((i) => i.id == 'remote-1' && i.name == 'Remote Item'), isTrue);
  });

  test('an incoming ItemUpdated event overwrites the local item in place', () async {
    final shoppingListRepository = ShoppingListRepository();
    final added = await shoppingListRepository.add(_localItem(id: 'ignored', name: 'Original'));
    final client = ShoppingHubClient(shoppingListRepository: shoppingListRepository, baseUrl: 'https://x');

    await client.handleItemUpdated(<Object?>[
      <String, dynamic>{
        'id': added.id,
        'name': 'Updated Remotely',
        'quantity': 5.0,
        'unit': null,
        'categoryId': '00000000-0001-0001-0001-000000000000',
        'categoryName': 'Dairy',
        'source': 'Manual',
        'isPurchased': true,
        'createdAt': added.createdAt.toUtc().toIso8601String(),
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      },
    ]);

    final items = await shoppingListRepository.getAll();
    final updated = items.firstWhere((i) => i.id == added.id);
    expect(updated.name, 'Updated Remotely');
    expect(updated.isPurchased, isTrue);
    expect(items.where((i) => i.id == added.id), hasLength(1));
  });

  test('an incoming ItemUpdated push overwrites local state outright even when a locally-queued '
      'outbox edit for the same item is now superseded (User Story 5: no client-side merge)', () async {
    final shoppingListRepository = ShoppingListRepository();
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    await householdRepository.setHouseholdId('house-1');
    final householdSyncService = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
    );

    final added = await shoppingListRepository.add(_localItem(id: 'ignored', name: 'Original'));
    // A local edit made while offline — still queued, not yet flushed (equivalent to what
    // ShoppingListRepository's onLocalUpdate hook would enqueue, per T040's wiring).
    added.name = 'My Local Edit';
    await shoppingListRepository.update(added);
    await householdSyncService.enqueueUpdate(added);
    final queuedBeforePush = await outboxRepository.list();
    expect(queuedBeforePush, isNotEmpty);

    final client = ShoppingHubClient(shoppingListRepository: shoppingListRepository, baseUrl: 'https://x');

    // Another member's edit reaches the server first and is pushed back down — this is the
    // winning state regardless of the still-queued local edit; no merge/conflict prompt.
    await client.handleItemUpdated(<Object?>[
      <String, dynamic>{
        'id': added.id,
        'name': 'Remote Wins',
        'quantity': null,
        'unit': null,
        'categoryId': '00000000-0001-0001-0001-000000000000',
        'categoryName': 'Dairy',
        'source': 'Manual',
        'isPurchased': false,
        'createdAt': added.createdAt.toUtc().toIso8601String(),
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      },
    ]);

    final items = await shoppingListRepository.getAll();
    expect(items.firstWhere((i) => i.id == added.id).name, 'Remote Wins');
    // The push itself never touches the outbox — the earlier local edit is still queued
    // there (it will simply overwrite again on its own eventual flush; no special-casing).
    final queuedAfterPush = await outboxRepository.list();
    expect(queuedAfterPush.length, queuedBeforePush.length);
  });

  test('an incoming ItemDeleted event removes the local item', () async {
    final shoppingListRepository = ShoppingListRepository();
    final added = await shoppingListRepository.add(_localItem(id: 'ignored', name: 'Doomed'));
    final client = ShoppingHubClient(shoppingListRepository: shoppingListRepository, baseUrl: 'https://x');

    await client.handleItemDeleted(<Object?>[added.id]);

    final items = await shoppingListRepository.getAll();
    expect(items.any((i) => i.id == added.id), isFalse);
  });
}
