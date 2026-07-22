import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/household_sync_service.dart';
import 'package:food_manager/services/outbox_repository.dart';

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  Future<T> withRealHttp<T>(Future<T> Function() body) async {
    final HttpOverrides? previous = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      return await body();
    } finally {
      HttpOverrides.global = previous;
    }
  }

  ShoppingItem item({String id = 'item-1'}) => ShoppingItem(
        id: id,
        name: 'Milk',
        categoryId: '00000000-0001-0001-0001-000000000000',
        source: ItemSource.manual,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

  test('a mutation with no live connection enqueues an outbox record instead of calling the endpoint', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    await householdRepository.setHouseholdId('house-1');

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:1', // nothing listens here — enqueue must not touch it
    );

    await service.enqueueAdd(item());

    final records = await outboxRepository.list();
    expect(records, hasLength(1));
    expect(records.single.type, 'shopping-item-add');
    expect(records.single.payload['householdId'], 'house-1');
    expect(records.single.payload['item']['id'], 'item-1');
  });

  test('enqueueUpdate() and enqueueDelete() write the documented payload shapes', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    await householdRepository.setHouseholdId('house-1');

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:1',
    );

    await service.enqueueUpdate(item());
    await service.enqueueDelete('item-1');

    final records = await outboxRepository.list();
    expect(records[0].type, 'shopping-item-update');
    expect(records[0].payload['item']['id'], 'item-1');
    expect(records[1].type, 'shopping-item-delete');
    expect(records[1].payload['itemId'], 'item-1');
  });

  test('flush() sends queued records in order against the household-sync-api endpoints', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    await householdRepository.setHouseholdId('house-1');

    final List<String> requestLog = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      requestLog.add('${request.method} ${request.uri.path}');
      await request.drain<void>();
      request.response.statusCode = request.method == 'POST' ? 201 : (request.method == 'PUT' ? 200 : 204);
      await request.response.close();
    });

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await service.enqueueAdd(item(id: 'a'));
    await service.enqueueUpdate(item(id: 'a'));
    await service.enqueueDelete('a');

    await withRealHttp(() => service.flush());

    expect(requestLog, <String>[
      'POST /households/house-1/items',
      'PUT /households/house-1/items/a',
      'DELETE /households/house-1/items/a',
    ]);

    final remaining = await outboxRepository.list();
    expect(remaining, isEmpty);

    await server.close(force: true);
  });

  test('flush() only acks server-confirmed records, leaving failures queued', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    await householdRepository.setHouseholdId('house-1');

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      await request.drain<void>();
      // Every request fails.
      request.response.statusCode = 500;
      await request.response.close();
    });

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await service.enqueueAdd(item());
    await withRealHttp(() => service.flush());

    final remaining = await outboxRepository.list();
    expect(remaining, hasLength(1));

    await server.close(force: true);
  });

  test('enqueue*() is a no-op when the list has never been shared (FR-006)', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    // householdId left unset — this device has never shared its list.

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:1',
    );

    await service.enqueueAdd(item());
    await service.enqueueUpdate(item());
    await service.enqueueDelete('item-1');

    final records = await outboxRepository.list();
    expect(records, isEmpty);
  });

  test('flush() ignores outbox records belonging to other features', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    await householdRepository.setHouseholdId('house-1');
    await outboxRepository.enqueue('client-error', <String, dynamic>{'message': 'boom'});

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final List<String> requestLog = <String>[];
    server.listen((HttpRequest request) async {
      requestLog.add(request.uri.path);
      await request.drain<void>();
      request.response.statusCode = 201;
      await request.response.close();
    });

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => service.flush());

    expect(requestLog, isEmpty);
    final remaining = await outboxRepository.list();
    expect(remaining, hasLength(1));
    expect(remaining.single.type, 'client-error');

    await server.close(force: true);
  });
}
