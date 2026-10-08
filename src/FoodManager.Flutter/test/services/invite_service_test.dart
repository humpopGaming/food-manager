import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/category_repository.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/invite_service.dart';
import 'package:food_manager/services/list_repository.dart';

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  Future<HttpServer> startServer(
    void Function(HttpRequest request, Map<String, dynamic> body) onRequest,
  ) async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      final String raw = await utf8.decoder.bind(request).join();
      final Map<String, dynamic> body = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw) as Map<String, dynamic>;
      onRequest(request, body);
    });
    return server;
  }

  // TestWidgetsFlutterBinding (needed above for asset/path_provider access)
  // installs a global HttpOverrides that makes every dart:io HttpClient
  // return a canned 400 — lift it for the duration of a real network call.
  Future<T> withRealHttp<T>(Future<T> Function() body) async {
    final HttpOverrides? previous = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      return await body();
    } finally {
      HttpOverrides.global = previous;
    }
  }

  test('first generateInvite() call for a list sends its current items/categories snapshot', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ShoppingList list = (await listRepository.getAllOrdered()).first;

    Map<String, dynamic>? receivedBody;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      receivedBody = body;
      request.response.statusCode = 201;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{
        'householdId': 'household-1',
        'inviteCode': '04821',
        'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
      }));
      await request.response.close();
    });

    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final InviteResult result = await withRealHttp(() => service.generateInvite(list.id, "Alex's phone"));

    expect(result.inviteCode, '04821');
    expect(receivedBody, isNotNull);
    expect(receivedBody!['householdId'], isNull);
    expect(receivedBody!['inviteeLabel'], "Alex's phone");
    expect(receivedBody!['name'], list.name);
    expect(receivedBody!['items'], isA<List<dynamic>>());
    expect(receivedBody!['categories'], isNotEmpty);

    final ShoppingList updated = await listRepository.getById(list.id);
    expect(updated.householdId, 'household-1');

    final HouseholdInfo info = await householdRepository.read();
    expect(updated.ownerDeviceId, info.deviceId);

    await server.close(force: true);
  });

  test('generateInvite() persists the returned householdId and expiry', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    final DateTime expiresAt = DateTime.now().toUtc().add(const Duration(hours: 1));

    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 201;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{
        'householdId': 'household-2',
        'inviteCode': '00042',
        'expiresAt': expiresAt.toIso8601String(),
      }));
      await request.response.close();
    });

    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final InviteResult result = await withRealHttp(() => service.generateInvite(list.id, "Alex's phone"));

    expect(result.expiresAt, expiresAt);
    await server.close(force: true);
  });

  test('a subsequent generateInvite() call for an already-shared list omits the item/category snapshot', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    await listRepository.setHouseholdId(list.id, 'existing-household', 'some-device');

    Map<String, dynamic>? receivedBody;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      receivedBody = body;
      request.response.statusCode = 201;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{
        'householdId': 'existing-household',
        'inviteCode': '99999',
        'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
      }));
      await request.response.close();
    });

    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => service.generateInvite(list.id, "Sam's tablet"));

    expect(receivedBody, isNotNull);
    expect(receivedBody!['householdId'], 'existing-household');
    expect(receivedBody!['inviteeLabel'], "Sam's tablet");
    expect(receivedBody!.containsKey('name'), isFalse);
    expect(receivedBody!.containsKey('items'), isFalse);
    expect(receivedBody!.containsKey('categories'), isFalse);

    await server.close(force: true);
  });

  // A list can still point at a household the server has no record of (found 2026-10-08 on a
  // phone: the list said "Shared" but its household was not on the dev server, so every share
  // failed with a misleading "check your connection"). The server answers 404 "Household not
  // found."; the app must keep the list's items, drop the dead link and share the list afresh.
  test('generateInvite() on a list whose household the server does not know re-shares it afresh', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    await listRepository.setHouseholdId(list.id, 'dead-household', 'some-device');

    final List<Map<String, dynamic>> received = <Map<String, dynamic>>[];
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      received.add(body);
      request.response.headers.contentType = ContentType.json;
      if (body['householdId'] == 'dead-household') {
        request.response.statusCode = 404;
        request.response.write(jsonEncode(<String, dynamic>{'title': 'Household not found.', 'status': 404}));
      } else {
        request.response.statusCode = 201;
        request.response.write(jsonEncode(<String, dynamic>{
          'householdId': 'fresh-household',
          'inviteCode': '24680',
          'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
        }));
      }
      await request.response.close();
    });

    final List<String> lost = <String>[];
    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
      onHouseholdLost: lost.add,
    );

    final InviteResult result = await withRealHttp(() => service.generateInvite(list.id, 'Kylie'));

    expect(result.inviteCode, '24680');
    expect(received, hasLength(2));
    expect(received[0]['householdId'], 'dead-household');
    // The retry is a first share: no householdId, and the list's own items/categories go up.
    expect(received[1].containsKey('householdId'), isFalse);
    expect(received[1]['name'], list.name);
    expect(received[1]['items'], isA<List<dynamic>>());
    expect(lost, <String>['dead-household']);

    final ShoppingList updated = await listRepository.getById(list.id);
    expect(updated.householdId, 'fresh-household');
    expect(updated.items.length, list.items.length);

    await server.close(force: true);
  });

  test('generateInvite() does not drop the link for a 404 that is not "Household not found."', () async {
    // e.g. API Gateway's own {"message":"Not Found"} for a wrong base URL or an older server:
    // that says nothing about the household, so the shared link must be left alone.
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    await listRepository.setHouseholdId(list.id, 'live-household', 'some-device');

    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 404;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'message': 'Not Found'}));
      await request.response.close();
    });

    final List<String> lost = <String>[];
    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
      onHouseholdLost: lost.add,
    );

    await expectLater(
      withRealHttp(() => service.generateInvite(list.id, 'Kylie')),
      throwsA(isA<InviteRequestException>().having((InviteRequestException e) => e.statusCode, 'statusCode', 404)),
    );
    expect(lost, isEmpty);
    expect((await listRepository.getById(list.id)).householdId, 'live-household');

    await server.close(force: true);
  });

  test('generateInvite() does not drop the link when the server says the device is not the owner (403)', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    await listRepository.setHouseholdId(list.id, 'someone-elses', 'some-device');

    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 403;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'title': "Only the list's owner can generate an invite."}));
      await request.response.close();
    });

    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(
      withRealHttp(() => service.generateInvite(list.id, 'Kylie')),
      throwsA(isA<InviteRequestException>()),
    );
    expect((await listRepository.getById(list.id)).householdId, 'someone-elses');

    await server.close(force: true);
  });

  test('InviteRequestException names the HTTP status (so error reports show why a share failed)', () {
    final InviteRequestException error = InviteRequestException(statusCode: 403, body: '{"title":"secret body"}');

    expect(error.toString(), contains('403'));
    expect(error.toString(), isNot(contains('secret body')));
  });

  // ── redeemInvite() ───────────────────────────────────────────────────────

  test('redeemInvite() success appends a new list, alongside existing ones, without touching them', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ShoppingList existingList = (await listRepository.getAllOrdered()).first;

    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{
        'householdId': 'joined-household',
        'name': 'Hardware Store',
        'ownerDeviceId': 'owner-device-1',
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'remote-item-1',
            'name': 'Remote Milk',
            'quantity': 1.0,
            'unit': 'L',
            'categoryId': '00000000-0001-0001-0001-000000000000',
            'categoryName': 'Dairy',
            'source': 'Manual',
            'isPurchased': false,
            'createdAt': DateTime.now().toUtc().toIso8601String(),
            'updatedAt': DateTime.now().toUtc().toIso8601String(),
          },
        ],
        'categories': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': '00000000-0001-0001-0001-000000000000',
            'name': 'Dairy',
            'displayOrder': 0,
            'isSystemDefault': true,
          },
        ],
      }));
      await request.response.close();
    });

    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final RedeemResult result = await withRealHttp(() => service.redeemInvite('04821'));

    expect(result.householdId, 'joined-household');

    final List<ShoppingList> allLists = await listRepository.getAllOrdered();
    expect(allLists.map((ShoppingList l) => l.id), contains(existingList.id));
    expect(allLists.map((ShoppingList l) => l.id), contains(result.listId));
    expect(allLists, hasLength(2));

    final ShoppingList joined = await listRepository.getById(result.listId);
    expect(joined.name, 'Hardware Store');
    expect(joined.items, hasLength(1));
    expect(joined.items.first.name, 'Remote Milk');
    expect(joined.householdId, 'joined-household');
    expect(joined.ownerDeviceId, 'owner-device-1');

    // Merged by name — "Dairy" already exists locally (system default), so no
    // duplicate category is created.
    final categories = await categoryRepository.getAll();
    expect(categories.where((c) => c.name == 'Dairy'), hasLength(1));

    await server.close(force: true);
  });

  test('redeemInvite() on an already-redeemed code surfaces a distinct error and leaves local state untouched', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final List<ShoppingList> originalLists = await listRepository.getAllOrdered();

    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 409;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'reason': 'already-redeemed'}));
      await request.response.close();
    });

    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(
      withRealHttp(() => service.redeemInvite('11111')),
      throwsA(isA<RedeemException>().having((RedeemException e) => e.reason, 'reason', RedeemFailureReason.alreadyRedeemed)),
    );

    final List<ShoppingList> afterLists = await listRepository.getAllOrdered();
    expect(afterLists.map((ShoppingList l) => l.id), originalLists.map((ShoppingList l) => l.id));

    await server.close(force: true);
  });

  test('redeemInvite() on an expired code surfaces a distinct error', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();

    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 409;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'reason': 'expired'}));
      await request.response.close();
    });

    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(
      withRealHttp(() => service.redeemInvite('22222')),
      throwsA(isA<RedeemException>().having((RedeemException e) => e.reason, 'reason', RedeemFailureReason.expired)),
    );

    await server.close(force: true);
  });

  test('redeemInvite() on an unknown code surfaces notFound', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();

    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 404;
      await request.response.close();
    });

    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(
      withRealHttp(() => service.redeemInvite('33333')),
      throwsA(isA<RedeemException>().having((RedeemException e) => e.reason, 'reason', RedeemFailureReason.notFound)),
    );

    await server.close(force: true);
  });
}
