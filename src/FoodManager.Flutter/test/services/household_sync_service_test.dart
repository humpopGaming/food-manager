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

  test('enqueueAdd() writes an outbox record instead of calling the endpoint', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:1', // nothing listens here — enqueue must not touch it
    );

    await service.enqueueAdd('house-1', item());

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

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:1',
    );

    await service.enqueueUpdate('house-1', item());
    await service.enqueueDelete('house-1', 'item-1');

    final records = await outboxRepository.list();
    expect(records[0].type, 'shopping-item-update');
    expect(records[0].payload['item']['id'], 'item-1');
    expect(records[1].type, 'shopping-item-delete');
    expect(records[1].payload['itemId'], 'item-1');
  });

  test('enqueueRename() and enqueueListDelete() write the documented payload shapes', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:1',
    );

    await service.enqueueRename('house-1', 'New Name');
    await service.enqueueListDelete('house-1');

    final records = await outboxRepository.list();
    expect(records[0].type, 'list-rename');
    expect(records[0].payload['householdId'], 'house-1');
    expect(records[0].payload['name'], 'New Name');
    expect(records[1].type, 'list-delete');
    expect(records[1].payload['householdId'], 'house-1');
  });

  test('flush() sends a list rename as PATCH and a list delete as DELETE with deviceId query param', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();

    final List<String> requestLog = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      requestLog.add('${request.method} ${request.uri.path}${request.uri.query.isEmpty ? '' : '?${request.uri.query}'}');
      await request.drain<void>();
      request.response.statusCode = request.method == 'PATCH' ? 200 : 204;
      await request.response.close();
    });

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await service.enqueueRename('house-1', 'New Name');
    await service.enqueueListDelete('house-1');

    await withRealHttp(() => service.flush());

    expect(requestLog[0], 'PATCH /households/house-1');
    expect(requestLog[1], startsWith('DELETE /households/house-1?deviceId='));

    final remaining = await outboxRepository.list();
    expect(remaining, isEmpty);

    await server.close(force: true);
  });

  test('flush() sends queued records in order against the household-list-sync endpoints', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();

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

    await service.enqueueAdd('house-1', item(id: 'a'));
    await service.enqueueUpdate('house-1', item(id: 'a'));
    await service.enqueueDelete('house-1', 'a');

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

    await service.enqueueAdd('house-1', item());
    await withRealHttp(() => service.flush());

    final remaining = await outboxRepository.list();
    expect(remaining, hasLength(1));

    await server.close(force: true);
  });

  test('flush() ignores outbox records belonging to other features', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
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
