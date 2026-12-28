import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/category_repository.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/invite_service.dart';
import 'package:food_manager/services/list_repository.dart';

import '../annotated_item.dart';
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
    await listRepository.updateItems<void>(list.id, (List<ShoppingItem> items) async {
      items.add(annotatedItem());
    });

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
    expectAnnotations((receivedBody!['items'] as List<dynamic>).single as Map<String, dynamic>);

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

  test('generateInvite() shares the list afresh when the server no longer has its household', () async {
    // A list can carry a household id the server has never heard of (deleted,
    // or shared while the other environment's build was installed — dev and
    // prod share one package, so the list data survives the swap). The server
    // answers 404; the app must share the list as a new household rather than
    // fail every time.
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    await listRepository.setHouseholdId(list.id, 'gone-household', 'some-device');

    final List<Map<String, dynamic>> bodies = <Map<String, dynamic>>[];
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      bodies.add(body);
      request.response.headers.contentType = ContentType.json;
      if (body['householdId'] == 'gone-household') {
        request.response.statusCode = 404;
        request.response.write(jsonEncode(<String, dynamic>{'title': 'Household not found.'}));
      } else {
        request.response.statusCode = 201;
        request.response.write(jsonEncode(<String, dynamic>{
          'householdId': 'fresh-household',
          'inviteCode': '31415',
          'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
        }));
      }
      await request.response.close();
    });

    String? established;
    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
      onHouseholdEstablished: (String id) => established = id,
    );

    final InviteResult result = await withRealHttp(() => service.generateInvite(list.id, "Sam's tablet"));

    expect(result.inviteCode, '31415');
    expect(bodies, hasLength(2));
    expect(bodies[1].containsKey('householdId'), isFalse);
    expect(bodies[1]['name'], list.name);
    expect(bodies[1]['items'], isA<List<dynamic>>());
    expect(bodies[1]['categories'], isNotEmpty);

    final ShoppingList updated = await listRepository.getById(list.id);
    final HouseholdInfo info = await householdRepository.read();
    expect(updated.householdId, 'fresh-household');
    expect(updated.ownerDeviceId, info.deviceId);
    expect(established, 'fresh-household');

    await server.close(force: true);
  });

  test('generateInvite() still fails, without sharing afresh, when the household exists but refuses', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    await listRepository.setHouseholdId(list.id, 'someone-elses-household', 'other-device');

    int calls = 0;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      calls++;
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
      withRealHttp(() => service.generateInvite(list.id, "Sam's tablet")),
      throwsA(isA<InviteRequestException>().having((InviteRequestException e) => e.statusCode, 'statusCode', 403)),
    );
    expect(calls, 1);
    expect((await listRepository.getById(list.id)).householdId, 'someone-elses-household');

    await server.close(force: true);
  });

  // ── redeemInvite() ───────────────────────────────────────────────────────

  test('redeemInvite() sends this device\'s secret, and a 429 becomes "too many tries"', () async {
    final ListRepository listRepository = ListRepository();
    final HouseholdRepository householdRepository = HouseholdRepository();
    final info = await householdRepository.read();

    String? receivedSecret;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      receivedSecret = request.headers.value(deviceSecretHeader);
      request.response.statusCode = 429;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'title': 'Too many invite codes tried.'}));
      await request.response.close();
    });

    final InviteService service = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: CategoryRepository(listRepository),
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(
      withRealHttp(() => service.redeemInvite('12345')),
      throwsA(isA<RedeemException>().having((RedeemException e) => e.reason, 'reason', RedeemFailureReason.tooManyTries)),
    );
    expect(receivedSecret, info.deviceSecret);
    expect(redeemFailureMessage(RedeemFailureReason.tooManyTries), contains('wait an hour'));

    await server.close(force: true);
  });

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
        'ownerMemberId': 'owner-member-1',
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
    expect(joined.ownerDeviceId, 'owner-member-1');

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

  test('generateInvite() sends this list\'s badge colours, and redeemInvite() starts the joined list with them', () async {
    final ListRepository listRepository = ListRepository();
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    await listRepository.updateAppearance(list.id, color: 'plum', textColor: 'yellow');

    Map<String, dynamic>? sent;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      final bool redeem = request.uri.path.endsWith('/redeem');
      if (!redeem) sent = body;
      request.response.statusCode = redeem ? 200 : 201;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(redeem
          ? <String, dynamic>{
              'householdId': 'household-2',
              'name': 'Theirs',
              'ownerMemberId': 'owner-member',
              'items': <dynamic>[],
              'categories': <dynamic>[],
              'badgeColor': 'coral',
              'badgeTextColor': null,
              'badgeOutlineColor': 'black',
            }
          : <String, dynamic>{
              'householdId': 'household-1',
              'inviteCode': '04821',
              'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
            }));
      await request.response.close();
    });
    final InviteService service = InviteService(
      householdRepository: HouseholdRepository(),
      listRepository: listRepository,
      categoryRepository: CategoryRepository(listRepository),
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => service.generateInvite(list.id, 'Sam'));
    expect(sent!['badgeColor'], 'plum');
    expect(sent!['badgeTextColor'], 'yellow');
    expect(sent!['badgeOutlineColor'], isNull);

    final RedeemResult result = await withRealHttp(() => service.redeemInvite('12345'));
    final ShoppingList joined = await listRepository.getById(result.listId);
    expect(joined.color, 'coral');
    expect(joined.textColor, isNull);
    expect(joined.outlineColor, 'black');
    // The sharer's own list is untouched.
    expect((await listRepository.getById(list.id)).color, 'plum');

    await server.close(force: true);
  });

  test('InviteRequestException names its status so a report says what failed', () {
    expect(InviteRequestException(statusCode: 400, body: '').toString(), contains('400'));
  });
}
