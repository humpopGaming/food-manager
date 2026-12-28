import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/household_sync_service.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/outbox_repository.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import '../annotated_item.dart';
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
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:1', // nothing listens here — enqueue must not touch it
    );

    await service.enqueueAdd('house-1', item());

    final records = await outboxRepository.list();
    expect(records, hasLength(1));
    expect(records.single.type, 'shopping-item-add');
    expect(records.single.payload['householdId'], 'house-1');
    expect(records.single.payload['item']['id'], 'item-1');
  });

  test('enqueueAdd() sends the note, Strike-through and purchased state (#127)', () async {
    final outboxRepository = OutboxRepository();
    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: HouseholdRepository(),
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:1',
    );

    await service.enqueueAdd('house-1', annotatedItem());

    expectAnnotations((await outboxRepository.list()).single.payload['item'] as Map<String, dynamic>);
  });

  test('enqueueUpdate() and enqueueDelete() write the documented payload shapes', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: ListRepository(),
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
      listRepository: ListRepository(),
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
      listRepository: ListRepository(),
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

  test('every sync call proves this device with its secret', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    final info = await householdRepository.read();

    final List<String?> secrets = <String?>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      secrets.add(request.headers.value(deviceSecretHeader));
      await request.drain<void>();
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(request.method == 'GET' ? '[]' : '{}');
      await request.response.close();
    });

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final listRepository = ListRepository();
    final seeded = (await listRepository.getAllOrdered()).first;
    await service.enqueueRename('house-1', 'New Name');
    await withRealHttp(() => service.flush());
    await withRealHttp(() => service.reconcile(
        'house-1', ShoppingListRepository(listId: seeded.id, listRepository: listRepository)));

    expect(secrets, isNotEmpty);
    expect(secrets, everyElement(info.deviceSecret));

    await server.close(force: true);
  });

  test('enqueueListDelete() flushes immediately, with no hub connection ever happening (bug #1)', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();

    final List<String> requestLog = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      requestLog.add('${request.method} ${request.uri.path}');
      await request.drain<void>();
      request.response.statusCode = 204;
      await request.response.close();
    });

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    // Deleting a shared list from Lists Home never opens a hub connection for
    // that household — flush() must not depend on one to run.
    await withRealHttp(() => service.enqueueListDelete('house-1'));

    expect(requestLog, <String>['DELETE /households/house-1']);
    expect(await outboxRepository.list(), isEmpty);

    await server.close(force: true);
  });

  test('enqueueRename() flushes immediately, with no hub connection ever happening (bug #1)', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();

    final List<String> requestLog = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      requestLog.add('${request.method} ${request.uri.path}');
      await request.drain<void>();
      request.response.statusCode = 200;
      await request.response.close();
    });

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => service.enqueueRename('house-1', 'New Name'));

    expect(requestLog, <String>['PATCH /households/house-1']);
    expect(await outboxRepository.list(), isEmpty);

    await server.close(force: true);
  });

  test('enqueueListDelete() leaves the record queued for later retry when the flush fails', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:1', // nothing listens here
    );

    await withRealHttp(() => service.enqueueListDelete('house-1'));

    final records = await outboxRepository.list();
    expect(records, hasLength(1));
    expect(records.single.type, 'list-delete');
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
      listRepository: ListRepository(),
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
      listRepository: ListRepository(),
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
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => service.flush());

    expect(requestLog, isEmpty);
    final remaining = await outboxRepository.list();
    expect(remaining, hasLength(1));
    expect(remaining.single.type, 'client-error');

    await server.close(force: true);
  });

  test('discardPendingFor() drops only the given household queued sync records (spec 020)', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:1',
    );
    await service.enqueueAdd('gone-house', item(id: 'a'));
    await service.enqueueRename('gone-house', 'New name');
    await service.enqueueAdd('kept-house', item(id: 'b'));
    await outboxRepository.enqueue('client-error', <String, dynamic>{'message': 'boom'});

    await service.discardPendingFor('gone-house');

    final remaining = await outboxRepository.list();
    expect(remaining.map((r) => r.type).toList(), <String>['shopping-item-add', 'client-error']);
    expect(remaining.first.payload['householdId'], 'kept-house');
  });

  test('reconcile() replaces local items with the server\'s authoritative list', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    final listRepository = ListRepository();
    final ShoppingList seeded = (await listRepository.getAllOrdered()).first;
    final shoppingListRepository = ShoppingListRepository(listId: seeded.id, listRepository: listRepository);

    // A stale local item that the server no longer has (e.g. deleted by another party while
    // this device wasn't connected) — reconcile must remove it, not just add what's missing.
    await shoppingListRepository.add(ShoppingItem(
      id: 'stale',
      name: 'Stale Item',
      categoryId: '00000000-0001-0001-0001-000000000000',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      await request.drain<void>();
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'from-server',
          'name': 'Bread',
          'quantity': null,
          'unit': null,
          'categoryId': '00000000-0001-0001-0001-000000000000',
          'categoryName': 'Bakery',
          'source': 'Voice',
          'isPurchased': false,
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        },
      ]));
      await request.response.close();
    });

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => service.reconcile('house-1', shoppingListRepository));

    final items = await shoppingListRepository.getAll();
    expect(items.map((ShoppingItem i) => i.id), <String>['from-server']);
    expect(items.single.name, 'Bread');

    await server.close(force: true);
  });

  test('reconcile() leaves local state untouched when the server request fails', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    final listRepository = ListRepository();
    final ShoppingList seeded = (await listRepository.getAllOrdered()).first;
    final shoppingListRepository = ShoppingListRepository(listId: seeded.id, listRepository: listRepository);
    final ShoppingItem kept = await shoppingListRepository.add(ShoppingItem(
      id: 'ignored',
      name: 'Kept Item',
      categoryId: '00000000-0001-0001-0001-000000000000',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: ListRepository(),
      baseUrl: 'http://127.0.0.1:1', // nothing listens here
    );

    await withRealHttp(() => service.reconcile('house-1', shoppingListRepository));

    final items = await shoppingListRepository.getAll();
    expect(items.map((ShoppingItem i) => i.id), <String>[kept.id]);
  });

  // Spec 016, FR-006: a device whose membership was removed must silently
  // lose the shared list on its next sync — distinguished from a mere
  // network hiccup (which leaves local state untouched, see above).
  test('reconcile() drops the local list and reports accessRevoked on a 403 (membership removed)', () async {
    final outboxRepository = OutboxRepository();
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    final listRepository = ListRepository();
    final ShoppingList shared = await listRepository.create('Shared List');
    await listRepository.setHouseholdId(shared.id, 'house-removed', 'owner-device');
    final shoppingListRepository = ShoppingListRepository(listId: shared.id, listRepository: listRepository);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      await request.drain<void>();
      request.response.statusCode = 403;
      await request.response.close();
    });

    final service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: listRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final SyncOutcome outcome =
        await withRealHttp(() => service.reconcile('house-removed', shoppingListRepository));

    expect(outcome, SyncOutcome.removed);
    final List<ShoppingList> remaining = await listRepository.getAllOrdered();
    expect(remaining.any((ShoppingList l) => l.id == shared.id), isFalse);

    await server.close(force: true);
  });

  // Spec 036, FR-002: a 401 means the server no longer recognises this phone. Waiting will not fix
  // it, so it must be told apart from being offline, and nothing local may be lost.
  test('reconcile() reports rejected on a 401 and keeps the list and its Items', () async {
    final listRepository = ListRepository();
    final householdRepository = HouseholdRepository();
    final ShoppingList shared = await listRepository.create('Shared List');
    await listRepository.setHouseholdId(shared.id, 'house-1', 'owner-device');
    final shoppingListRepository = ShoppingListRepository(listId: shared.id, listRepository: listRepository);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      await request.drain<void>();
      request.response.statusCode = 401;
      await request.response.close();
    });
    final service = HouseholdSyncService(
      outboxRepository: OutboxRepository(),
      householdRepository: householdRepository,
      listRepository: listRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final SyncOutcome outcome = await withRealHttp(() => service.reconcile('house-1', shoppingListRepository));

    expect(outcome, SyncOutcome.rejected);
    expect((await listRepository.getById(shared.id)).householdId, 'house-1');
    await server.close(force: true);
  });

  test('reconcile() reports failed, not rejected, when the server cannot be reached', () async {
    final listRepository = ListRepository();
    final ShoppingList seeded = (await listRepository.getAllOrdered()).first;
    final service = HouseholdSyncService(
      outboxRepository: OutboxRepository(),
      householdRepository: HouseholdRepository(),
      listRepository: listRepository,
      baseUrl: 'http://127.0.0.1:1',
    );

    final SyncOutcome outcome = await withRealHttp(() =>
        service.reconcile('house-1', ShoppingListRepository(listId: seeded.id, listRepository: listRepository)));

    expect(outcome, SyncOutcome.failed);
  });
}
