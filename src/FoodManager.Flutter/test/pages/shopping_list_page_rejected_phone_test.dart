import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/household_sync_service.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/outbox_repository.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import '../test_support.dart';

/// Spec 036, FR-002 / FR-003: the server answers 401 when it no longer recognises this phone. The
/// list says so, and offers a new identity that keeps every Item.
Future<T> _withRealHttp<T>(Future<T> Function() body) async {
  final HttpOverrides? previous = HttpOverrides.current;
  HttpOverrides.global = null;
  try {
    return await body();
  } finally {
    HttpOverrides.global = previous;
  }
}

Future<HttpServer> _rejectingServer() async {
  final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((HttpRequest request) async {
    await request.drain<void>();
    request.response.statusCode = 401;
    await request.response.close();
  });
  return server;
}

const Key _banner = Key('shopping-list-rejected-banner');
const Key _reconnect = Key('shopping-list-rejected-reconnect');

void main() {
  setUp(createTempDocumentsDir);

  late AppServices services;
  late HouseholdRepository householdRepository;
  late HttpServer server;
  late ShoppingList list;

  Future<void> setUpRejectedList(WidgetTester tester) async {
    await tester.runAsync(() async {
      server = await _rejectingServer();
      householdRepository = HouseholdRepository();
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
      await ShoppingListRepository(listId: list.id, listRepository: services.listRepository).add(ShoppingItem(
        id: '',
        name: 'Milk',
        categoryId: '00000000-0001-0001-0001-000000000000',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));
      await services.listRepository.setHouseholdId(list.id, 'household-1', 'someone-else');
      list = await services.listRepository.getById(list.id);
    });
    await _withRealHttp(() async {
      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
      await settleRealIO(tester);
    });
  }

  testWidgets('a rejected phone is told so on the list, and the Items stay', (tester) async {
    await setUpRejectedList(tester);

    expect(find.byKey(_banner), findsOneWidget);
    expect(find.text('Milk'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => server.close(force: true));
  });

  testWidgets('Reconnect asks first; confirming takes a new identity and unshares, keeping Items',
      (tester) async {
    await setUpRejectedList(tester);
    late final HouseholdInfo before;
    await tester.runAsync(() async => before = await householdRepository.read());

    await tester.tap(find.byKey(_reconnect));
    await tester.pumpAndSettle();
    expect(find.textContaining('new invite'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(FmConfirmDialog), matching: find.text('Reconnect')));
    await settleRealIO(tester);

    await tester.runAsync(() async {
      final HouseholdInfo after = await householdRepository.read();
      expect(after.deviceId, isNot(before.deviceId));
      expect(after.deviceSecret, isNot(before.deviceSecret));
      final ShoppingList now = await services.listRepository.getById(list.id);
      expect(now.householdId, isNull);
      expect(now.items.map((ShoppingItem i) => i.name), <String>['Milk']);
      await server.close(force: true);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
