import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/household_sync_service.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/outbox_repository.dart';

import '../test_support.dart';

/// Regression coverage for the 2026-09-29 bug: an item added remotely (by
/// Alexa's `AddItemIntent`, or by another device) never appeared in the app.
/// Root cause — `HouseholdSyncService.reconcile()` (the only code path that
/// pulls the server's item list down) only ever ran from a SignalR hub
/// `onConnected` callback, and that hub could never actually connect against
/// the AWS Lambda + HTTP API Gateway backend (no WebSocket-capable API
/// Gateway exists). `AppServices.syncListWithServer` / `ShoppingListPage`'s
/// poll (page open, timer, app resume, pull-to-refresh) replaces it.
///
/// `TestWidgetsFlutterBinding` installs a global `HttpOverrides` that makes
/// every `dart:io` `HttpClient` return a canned response — lifted here for
/// the real call to the fake server, same precedent as
/// `shopping_list_page_test.dart`'s `_withRealHttp`.
Future<T> _withRealHttp<T>(Future<T> Function() body) async {
  final HttpOverrides? previous = HttpOverrides.current;
  HttpOverrides.global = null;
  try {
    return await body();
  } finally {
    HttpOverrides.global = previous;
  }
}

/// Serves a single `GET /households/{id}/items` response — the same shape
/// `HouseholdItemsController.GetItems` returns — containing one
/// `Source: "Voice"` item, standing in for something Alexa's
/// `AlexaController.HandleAddItemAsync` wrote to DynamoDB.
Future<HttpServer> _startItemsServer(String itemName) async {
  final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((HttpRequest request) async {
    await request.drain<void>();
    request.response.statusCode = 200;
    request.response.headers.contentType = ContentType.json;
    final DateTime now = DateTime.now().toUtc();
    request.response.write(jsonEncode(<Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'voice-item-1',
        'name': itemName,
        'quantity': null,
        'unit': null,
        'categoryId': '00000000-0009-0009-0009-000000000000',
        'categoryName': 'Uncategorized',
        'source': 'Voice',
        'isPurchased': false,
        'createdAt': now.toIso8601String(),
        'updatedAt': now.toIso8601String(),
      },
    ]));
    await request.response.close();
  });
  return server;
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets(
      'opening a shared list pulls down an item another party (e.g. Alexa) added to the server, with no hub involved',
      (tester) async {
    late final HttpServer server;
    late final AppServices services;
    late ShoppingList list;

    await tester.runAsync(() async {
      server = await _startItemsServer('Dog food');
      final HouseholdRepository householdRepository = HouseholdRepository();
      services = AppServices(
        householdRepositoryOverride: householdRepository,
        householdSyncServiceOverride: HouseholdSyncService(
          outboxRepository: OutboxRepository(),
          householdRepository: householdRepository,
          listRepository: ListRepository(),
          baseUrl: 'http://127.0.0.1:${server.port}',
        ),
      );
      list = await services.listRepository.create('My List');
      final String deviceId = (await householdRepository.read()).deviceId;
      // Marks the list as shared/synced, without ever touching a hub —
      // exactly the state a designated-for-Alexa list is in.
      await services.listRepository.setHouseholdId(list.id, 'household-1', deviceId);
      list = await services.listRepository.getById(list.id);
    });

    await _withRealHttp(() async {
      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
      await settleRealIO(tester);
    });

    expect(find.text('Dog food'), findsOneWidget);

    await tester.runAsync(() => server.close(force: true));
  });

  // 2026-10-01 emulator repro: sharing a list from inside its open page left
  // the page holding the pre-share ShoppingList (householdId null), so every
  // sync tick skipped it and Alexa's items never appeared until reopening.
  testWidgets('a list shared after its page was given the list still syncs', (tester) async {
    late final HttpServer server;
    late final AppServices services;
    late ShoppingList unsharedSnapshot;

    await tester.runAsync(() async {
      server = await _startItemsServer('Oat milk');
      final HouseholdRepository householdRepository = HouseholdRepository();
      services = AppServices(
        householdRepositoryOverride: householdRepository,
        householdSyncServiceOverride: HouseholdSyncService(
          outboxRepository: OutboxRepository(),
          householdRepository: householdRepository,
          listRepository: ListRepository(),
          baseUrl: 'http://127.0.0.1:${server.port}',
        ),
      );
      unsharedSnapshot = await services.listRepository.create('My List');
      final String deviceId = (await householdRepository.read()).deviceId;
      await services.listRepository.setHouseholdId(unsharedSnapshot.id, 'household-1', deviceId);
    });

    expect(unsharedSnapshot.householdId, isNull);

    await _withRealHttp(() async {
      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: unsharedSnapshot)));
      await settleRealIO(tester);
    });

    expect(find.text('Oat milk'), findsOneWidget);

    await tester.runAsync(() => server.close(force: true));
  });

  // ── The shared copy no longer exists on the server (found 2026-10-08) ────────

  Future<HttpServer> startHouseholdNotFoundServer() async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      await request.drain<void>();
      request.response.statusCode = 404;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"title":"Household not found.","status":404}');
      await request.response.close();
    });
    return server;
  }

  testWidgets('opening a list whose shared copy is gone makes it a personal list and says so once', (tester) async {
    late final HttpServer server;
    late final AppServices services;
    late ShoppingList list;

    await tester.runAsync(() async {
      server = await startHouseholdNotFoundServer();
      final HouseholdRepository householdRepository = HouseholdRepository();
      services = AppServices(
        householdRepositoryOverride: householdRepository,
        householdSyncServiceOverride: HouseholdSyncService(
          outboxRepository: OutboxRepository(),
          householdRepository: householdRepository,
          listRepository: ListRepository(),
          baseUrl: 'http://127.0.0.1:${server.port}',
        ),
      );
      list = await services.listRepository.create('Weekly shop');
      final String deviceId = (await householdRepository.read()).deviceId;
      await services.listRepository.setHouseholdId(list.id, 'dead-household', deviceId);
      list = await services.listRepository.getById(list.id);
    });

    await _withRealHttp(() async {
      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
      await settleRealIO(tester);
    });

    expect(find.text('Weekly shop'), findsWidgets, reason: 'the owner stays on their list');
    expect(
      find.text('The shared copy of "Weekly shop" no longer exists, so it is now a personal list on this phone.'),
      findsOneWidget,
    );
    final ShoppingList after = await tester.runAsync(() => services.listRepository.getById(list.id)) as ShoppingList;
    expect(after.householdId, isNull);

    // Later syncs have nothing left to say: let the periodic tick pass and the message is not repeated.
    await _withRealHttp(() async {
      await tester.pump(const Duration(minutes: 2));
      await settleRealIO(tester, cycles: 10);
    });
    await tester.pump(const Duration(seconds: 10));
    expect(find.textContaining('no longer exists'), findsNothing);

    await tester.runAsync(() => server.close(force: true));
  });

  testWidgets('opening a list this device only joined, whose shared copy is gone, removes it and says so', (tester) async {
    late final HttpServer server;
    late final AppServices services;
    late ShoppingList list;
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

    await tester.runAsync(() async {
      server = await startHouseholdNotFoundServer();
      final HouseholdRepository householdRepository = HouseholdRepository();
      await householdRepository.read();
      services = AppServices(
        householdRepositoryOverride: householdRepository,
        householdSyncServiceOverride: HouseholdSyncService(
          outboxRepository: OutboxRepository(),
          householdRepository: householdRepository,
          listRepository: ListRepository(),
          baseUrl: 'http://127.0.0.1:${server.port}',
        ),
      );
      list = await services.listRepository.create('Their list');
      await services.listRepository.setHouseholdId(list.id, 'dead-household', 'someone-elses-device');
      list = await services.listRepository.getById(list.id);
    });

    await _withRealHttp(() async {
      await pumpWithRealIO(
        tester,
        MaterialApp(navigatorKey: navigatorKey, home: const Scaffold(body: Text('Lists Home'))),
      );
      // Built inside runAsync, like pumpWithRealIO does for the first page: the page starts its
      // sync in initState, and real file/socket I/O only progresses outside fake time.
      await tester.runAsync(() async {
        navigatorKey.currentState!
            .push(MaterialPageRoute<void>(builder: (_) => ShoppingListPage(services: services, list: list)));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 800));
      });
      await settleRealIO(tester);
    });

    expect(find.text('Lists Home'), findsOneWidget, reason: 'the page closes, back to the lists');
    expect(
      find.text('The shared list "Their list" no longer exists, so it has been removed from this phone.'),
      findsOneWidget,
    );
    final List<ShoppingList> remaining =
        await tester.runAsync(() => services.listRepository.getAllOrdered()) as List<ShoppingList>;
    expect(remaining.any((ShoppingList l) => l.id == list.id), isFalse);

    await tester.runAsync(() => server.close(force: true));
  });

  // In the real app the page is tab content inside RootShellPage, not a route, so leaving a list
  // that is gone goes through `onListGone` (the shell returns to Lists Home); popping the
  // Navigator, as the tests above exercise for a directly pushed page, does nothing there.
  Future<HttpServer> openWithOnListGone(
    WidgetTester tester, {
    required int status,
    required String body,
    required String? ownerDeviceId,
    required String listName,
    required void Function() onGone,
  }) async {
    late final HttpServer server;
    late final AppServices services;
    late ShoppingList list;
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest request) async {
        await request.drain<void>();
        request.response.statusCode = status;
        request.response.headers.contentType = ContentType.json;
        request.response.write(body);
        await request.response.close();
      });
      final HouseholdRepository householdRepository = HouseholdRepository();
      final String deviceId = (await householdRepository.read()).deviceId;
      services = AppServices(
        householdRepositoryOverride: householdRepository,
        householdSyncServiceOverride: HouseholdSyncService(
          outboxRepository: OutboxRepository(),
          householdRepository: householdRepository,
          listRepository: ListRepository(),
          baseUrl: 'http://127.0.0.1:${server.port}',
        ),
      );
      list = await services.listRepository.create(listName);
      await services.listRepository.setHouseholdId(list.id, 'gone-household', ownerDeviceId ?? deviceId);
      list = await services.listRepository.getById(list.id);
    });
    await _withRealHttp(() async {
      await pumpWithRealIO(
        tester,
        MaterialApp(home: ShoppingListPage(services: services, list: list, onListGone: onGone)),
      );
      await settleRealIO(tester);
    });
    return server;
  }

  testWidgets('a joined list whose shared copy is gone is left through onListGone, with a message', (tester) async {
    int gone = 0;
    final server = await openWithOnListGone(
      tester,
      status: 404,
      body: '{"title":"Household not found.","status":404}',
      ownerDeviceId: 'someone-elses-device',
      listName: 'Their list',
      onGone: () => gone++,
    );

    expect(gone, 1);
    expect(find.text('The shared list "Their list" no longer exists, so it has been removed from this phone.'),
        findsOneWidget);

    await tester.runAsync(() => server.close(force: true));
  });

  testWidgets('being removed from a shared list (403) is left through onListGone, silently', (tester) async {
    int gone = 0;
    final server = await openWithOnListGone(
      tester,
      status: 403,
      body: '',
      ownerDeviceId: 'someone-elses-device',
      listName: 'Removed list',
      onGone: () => gone++,
    );

    expect(gone, 1);
    expect(find.byType(SnackBar), findsNothing, reason: 'the membership removal stays silent (spec 016 FR-006)');

    await tester.runAsync(() => server.close(force: true));
  });

  testWidgets('an owned list whose shared copy is gone is kept, so onListGone is not called', (tester) async {
    int gone = 0;
    final server = await openWithOnListGone(
      tester,
      status: 404,
      body: '{"title":"Household not found.","status":404}',
      ownerDeviceId: null,
      listName: 'Weekly shop',
      onGone: () => gone++,
    );

    expect(gone, 0);
    expect(find.text('The shared copy of "Weekly shop" no longer exists, so it is now a personal list on this phone.'),
        findsOneWidget);

    await tester.runAsync(() => server.close(force: true));
  });
}
