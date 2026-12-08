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
Future<HttpServer> _startItemsServer(String itemName,
    {String categoryId = '00000000-0009-0009-0009-000000000000'}) async {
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
        'categoryId': categoryId,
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

  testWidgets('an Item in a Category this phone does not have is shown, not dropped', (tester) async {
    late final HttpServer server;
    late final AppServices services;
    late ShoppingList list;

    await tester.runAsync(() async {
      server = await _startItemsServer('Dog food', categoryId: 'another-members-category');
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
}
