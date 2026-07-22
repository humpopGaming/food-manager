import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/category_repository.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/invite_service.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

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

  test('first generateInvite() call sends the current items/categories snapshot', () async {
    final shoppingListRepository = ShoppingListRepository();
    final categoryRepository = CategoryRepository(shoppingListRepository);
    final householdRepository = HouseholdRepository();

    final existingItems = await shoppingListRepository.getAll();

    Map<String, dynamic>? receivedBody;
    final server = await startServer((request, body) async {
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

    final service = InviteService(
      householdRepository: householdRepository,
      shoppingListRepository: shoppingListRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final result = await withRealHttp(() => service.generateInvite());

    expect(result.inviteCode, '04821');
    expect(receivedBody, isNotNull);
    expect(receivedBody!['householdId'], isNull);
    final items = receivedBody!['items'] as List<dynamic>;
    expect(items, hasLength(existingItems.length));
    expect((items.first as Map<String, dynamic>)['id'], existingItems.first.id);
    expect(receivedBody!['categories'], isNotEmpty);

    final info = await householdRepository.read();
    expect(info.householdId, 'household-1');

    await server.close(force: true);
  });

  test('generateInvite() persists the returned householdId and expiry', () async {
    final shoppingListRepository = ShoppingListRepository();
    final categoryRepository = CategoryRepository(shoppingListRepository);
    final householdRepository = HouseholdRepository();
    final expiresAt = DateTime.now().toUtc().add(const Duration(hours: 1));

    final server = await startServer((request, body) async {
      request.response.statusCode = 201;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{
        'householdId': 'household-2',
        'inviteCode': '00042',
        'expiresAt': expiresAt.toIso8601String(),
      }));
      await request.response.close();
    });

    final service = InviteService(
      householdRepository: householdRepository,
      shoppingListRepository: shoppingListRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final result = await withRealHttp(() => service.generateInvite());

    expect(result.expiresAt, expiresAt);
    await server.close(force: true);
  });

  test('a subsequent generateInvite() call (household already set) omits the item/category snapshot', () async {
    final shoppingListRepository = ShoppingListRepository();
    final categoryRepository = CategoryRepository(shoppingListRepository);
    final householdRepository = HouseholdRepository();
    await householdRepository.read();
    await householdRepository.setHouseholdId('existing-household');

    Map<String, dynamic>? receivedBody;
    final server = await startServer((request, body) async {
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

    final service = InviteService(
      householdRepository: householdRepository,
      shoppingListRepository: shoppingListRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => service.generateInvite());

    expect(receivedBody, isNotNull);
    expect(receivedBody!['householdId'], 'existing-household');
    expect(receivedBody!.containsKey('items'), isFalse);
    expect(receivedBody!.containsKey('categories'), isFalse);

    await server.close(force: true);
  });

  // ── redeemInvite() (T025) ──────────────────────────────────────────────────

  test('redeemInvite() success replaces local list/category state and persists householdId', () async {
    final shoppingListRepository = ShoppingListRepository();
    final categoryRepository = CategoryRepository(shoppingListRepository);
    final householdRepository = HouseholdRepository();

    final server = await startServer((request, body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{
        'householdId': 'joined-household',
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

    final service = InviteService(
      householdRepository: householdRepository,
      shoppingListRepository: shoppingListRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final result = await withRealHttp(() => service.redeemInvite('04821'));

    expect(result.householdId, 'joined-household');

    final items = await shoppingListRepository.getAll();
    expect(items, hasLength(1));
    expect(items.first.name, 'Remote Milk');

    final categories = await categoryRepository.getAllOrdered();
    expect(categories, hasLength(1));
    expect(categories.first.name, 'Dairy');

    final info = await householdRepository.read();
    expect(info.householdId, 'joined-household');

    await server.close(force: true);
  });

  test('redeemInvite() on an already-redeemed code surfaces a distinct error and leaves local state untouched', () async {
    final shoppingListRepository = ShoppingListRepository();
    final categoryRepository = CategoryRepository(shoppingListRepository);
    final householdRepository = HouseholdRepository();
    final originalItems = await shoppingListRepository.getAll();

    final server = await startServer((request, body) async {
      request.response.statusCode = 409;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'reason': 'already-redeemed'}));
      await request.response.close();
    });

    final service = InviteService(
      householdRepository: householdRepository,
      shoppingListRepository: shoppingListRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(
      withRealHttp(() => service.redeemInvite('11111')),
      throwsA(isA<RedeemException>().having((e) => e.reason, 'reason', RedeemFailureReason.alreadyRedeemed)),
    );

    final items = await shoppingListRepository.getAll();
    expect(items.map((i) => i.id), originalItems.map((i) => i.id));
    final info = await householdRepository.read();
    expect(info.householdId, isNull);

    await server.close(force: true);
  });

  test('redeemInvite() on an expired code surfaces a distinct error', () async {
    final shoppingListRepository = ShoppingListRepository();
    final categoryRepository = CategoryRepository(shoppingListRepository);
    final householdRepository = HouseholdRepository();

    final server = await startServer((request, body) async {
      request.response.statusCode = 409;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'reason': 'expired'}));
      await request.response.close();
    });

    final service = InviteService(
      householdRepository: householdRepository,
      shoppingListRepository: shoppingListRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(
      withRealHttp(() => service.redeemInvite('22222')),
      throwsA(isA<RedeemException>().having((e) => e.reason, 'reason', RedeemFailureReason.expired)),
    );

    await server.close(force: true);
  });

  test('redeemInvite() on an unknown code surfaces notFound', () async {
    final shoppingListRepository = ShoppingListRepository();
    final categoryRepository = CategoryRepository(shoppingListRepository);
    final householdRepository = HouseholdRepository();

    final server = await startServer((request, body) async {
      request.response.statusCode = 404;
      await request.response.close();
    });

    final service = InviteService(
      householdRepository: householdRepository,
      shoppingListRepository: shoppingListRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(
      withRealHttp(() => service.redeemInvite('33333')),
      throwsA(isA<RedeemException>().having((e) => e.reason, 'reason', RedeemFailureReason.notFound)),
    );

    await server.close(force: true);
  });
}
