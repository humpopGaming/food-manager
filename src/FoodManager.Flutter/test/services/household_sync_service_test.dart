import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/household_sync_service.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/outbox_repository.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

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

    final ReconcileResult result =
        await withRealHttp(() => service.reconcile('house-removed', shoppingListRepository));

    expect(result, ReconcileResult.accessRevoked);
    final List<ShoppingList> remaining = await listRepository.getAllOrdered();
    expect(remaining.any((ShoppingList l) => l.id == shared.id), isFalse);

    await server.close(force: true);
  });

  // ── The server has no such household ("Household not found.", 404) ──────────
  //
  // Found 2026-10-08: a list can still point at a household the server never had or has since
  // lost (carried over from another environment on an update, a restored older backup, or the
  // owner deleting the list). The list stayed "Shared" forever, its sync failing quietly and its
  // queued changes retried forever. Only the server's own "Household not found." reply counts.

  Future<HttpServer> serveStatus(int status, String body) async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      await request.drain<void>();
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(body);
      await request.response.close();
    });
    return server;
  }

  const String householdNotFoundBody = '{"title":"Household not found.","status":404}';

  test('reconcile() on "Household not found." unlinks a list this device owns, keeping its items', () async {
    final OutboxRepository outboxRepository = OutboxRepository();
    final HouseholdRepository householdRepository = HouseholdRepository();
    final String deviceId = (await householdRepository.read()).deviceId;
    final ListRepository listRepository = ListRepository();
    final ShoppingList list = await listRepository.create('Weekly shop');
    await listRepository.setHouseholdId(list.id, 'dead-household', deviceId);
    final ShoppingListRepository shoppingListRepository =
        ShoppingListRepository(listId: list.id, listRepository: listRepository);
    final ShoppingItem kept = await shoppingListRepository.add(ShoppingItem(
      id: 'ignored',
      name: 'Kept Item',
      categoryId: '00000000-0001-0001-0001-000000000000',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));

    final HttpServer server = await serveStatus(404, householdNotFoundBody);
    final HouseholdSyncService service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: listRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );
    // A change queued for the dead household while it was still believed to exist.
    await withRealHttp(() => service.enqueueAdd('dead-household', kept));
    expect(await outboxRepository.list(), isNotEmpty);

    final ReconcileResult result = await withRealHttp(() => service.reconcile('dead-household', shoppingListRepository));

    expect(result, ReconcileResult.unlinked);
    final ShoppingList after = await listRepository.getById(list.id);
    expect(after.householdId, isNull);
    expect(after.ownerDeviceId, isNull);
    expect((await shoppingListRepository.getAll()).map((ShoppingItem i) => i.id), <String>[kept.id]);
    expect(await outboxRepository.list(), isEmpty, reason: 'queued changes for the dead household are dropped');

    await server.close(force: true);
  });

  test('reconcile() on "Household not found." removes a list this device only joined', () async {
    final OutboxRepository outboxRepository = OutboxRepository();
    final HouseholdRepository householdRepository = HouseholdRepository();
    await householdRepository.read();
    final ListRepository listRepository = ListRepository();
    final ShoppingList list = await listRepository.create('Their list');
    await listRepository.setHouseholdId(list.id, 'dead-household', 'someone-elses-device');
    final ShoppingListRepository shoppingListRepository =
        ShoppingListRepository(listId: list.id, listRepository: listRepository);

    final HttpServer server = await serveStatus(404, householdNotFoundBody);
    final HouseholdSyncService service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: listRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final ReconcileResult result = await withRealHttp(() => service.reconcile('dead-household', shoppingListRepository));

    expect(result, ReconcileResult.sharedListGone);
    expect((await listRepository.getAllOrdered()).any((ShoppingList l) => l.id == list.id), isFalse);

    await server.close(force: true);
  });

  test('reconcile() with no recorded owner keeps the list (unlinks) rather than deleting it', () async {
    // A list with a household but no owner on record cannot be shown to be someone else's, so the
    // safe reading is "keep the user's data".
    final OutboxRepository outboxRepository = OutboxRepository();
    final HouseholdRepository householdRepository = HouseholdRepository();
    await householdRepository.read();
    final ListRepository listRepository = ListRepository();
    final ShoppingList list = await listRepository.create('Old list');
    await listRepository.setHouseholdId(list.id, 'dead-household', null);
    final ShoppingListRepository shoppingListRepository =
        ShoppingListRepository(listId: list.id, listRepository: listRepository);

    final HttpServer server = await serveStatus(404, householdNotFoundBody);
    final HouseholdSyncService service = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: listRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final ReconcileResult result = await withRealHttp(() => service.reconcile('dead-household', shoppingListRepository));

    expect(result, ReconcileResult.unlinked);
    expect((await listRepository.getById(list.id)).householdId, isNull);

    await server.close(force: true);
  });

  for (final ({int status, String body, String why}) c in <({int status, String body, String why})>[
    (status: 404, body: '{"message":"Not Found"}', why: "API Gateway's own 404 (wrong address or older server)"),
    (status: 404, body: '', why: 'an empty 404'),
    (status: 404, body: 'not json', why: 'a 404 that is not a problem response'),
    (status: 500, body: '{"title":"Household not found."}', why: 'a server error, whatever it says'),
  ]) {
    test('reconcile() leaves a shared list alone on ${c.why}', () async {
      final OutboxRepository outboxRepository = OutboxRepository();
      final HouseholdRepository householdRepository = HouseholdRepository();
      final String deviceId = (await householdRepository.read()).deviceId;
      final ListRepository listRepository = ListRepository();
      final ShoppingList list = await listRepository.create('Shared list');
      await listRepository.setHouseholdId(list.id, 'live-household', deviceId);
      final ShoppingListRepository shoppingListRepository =
          ShoppingListRepository(listId: list.id, listRepository: listRepository);

      final HttpServer server = await serveStatus(c.status, c.body);
      final HouseholdSyncService service = HouseholdSyncService(
        outboxRepository: outboxRepository,
        householdRepository: householdRepository,
        listRepository: listRepository,
        baseUrl: 'http://127.0.0.1:${server.port}',
      );

      final ReconcileResult result =
          await withRealHttp(() => service.reconcile('live-household', shoppingListRepository));

      expect(result, ReconcileResult.none);
      expect((await listRepository.getById(list.id)).householdId, 'live-household');

      await server.close(force: true);
    });
  }
}
