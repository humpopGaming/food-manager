import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/connectivity_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/membership_service.dart';

import '../test_support.dart';

/// `TestWidgetsFlutterBinding` installs a global `HttpOverrides` that makes
/// every `dart:io` `HttpClient` return a canned response — lift it for the
/// duration of a real network call to the fake members server (same
/// precedent as `invite_service_test.dart`).
Future<T> _withRealHttp<T>(Future<T> Function() body) async {
  final HttpOverrides? previous = HttpOverrides.current;
  HttpOverrides.global = null;
  try {
    return await body();
  } finally {
    HttpOverrides.global = previous;
  }
}

Future<HttpServer> _startMembersServer(List<Map<String, dynamic>> members) async {
  final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((HttpRequest request) async {
    request.response.statusCode = 200;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(members));
    await request.response.close();
  });
  return server;
}

Future<AppServices> _servicesWithMembers(HttpServer server) async {
  final HouseholdRepository householdRepository = HouseholdRepository();
  return AppServices(
    householdRepositoryOverride: householdRepository,
    membershipService: MembershipService(
      householdRepository: householdRepository,
      connectivityService: ConnectivityService(),
      baseUrl: 'http://127.0.0.1:${server.port}',
    ),
  );
}

ShoppingItem _item(String name) {
  final DateTime now = DateTime.now().toUtc();
  return ShoppingItem(
    id: '',
    name: name,
    categoryId: '00000000-0000-0000-0000-000000000000', // "Produce" — a real seeded category
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('shows only the items belonging to the list it was constructed with', (tester) async {
    final AppServices services = AppServices();
    late final ShoppingList secondList;

    await tester.runAsync(() async {
      // Create the second list *before* reading the full list (rather than
      // after) — the reverse order has proven unreliable in this
      // environment for a `testWidgets` test mixing a JsonStore read with a
      // subsequent write in the same real-I/O excursion.
      secondList = await services.listRepository.create('Hardware Store');
      final ShoppingList firstList =
          (await services.listRepository.getAllOrdered()).firstWhere((l) => l.id != secondList.id);
      await services.shoppingListRepositoryFor(firstList).add(_item('Milk'));
      await services.shoppingListRepositoryFor(secondList).add(_item('Hammer'));
      await tester.pumpWidget(MaterialApp(home: ShoppingListPage(services: services, list: secondList)));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pump();
    await settleRealIO(tester);

    expect(find.text('Hammer'), findsOneWidget);
    expect(find.text('Milk'), findsNothing);
  });

  // Spec 016, US1, FR-001: the owner can start sharing from the list's own
  // AppBar overflow menu, not only from Lists Home.
  testWidgets('owner sees a "Share list" entry in the overflow menu', (tester) async {
    final AppServices services = AppServices();
    late ShoppingList list;
    await tester.runAsync(() async {
      list = await services.listRepository.create('Hardware Store');
    });

    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
    await settleRealIO(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // popup menu open animation

    expect(find.widgetWithText(PopupMenuItem<String>, 'Share list'), findsOneWidget);
  });

  testWidgets('non-owner member does not see a "Share list" entry', (tester) async {
    final AppServices services = AppServices();
    late ShoppingList list;
    await tester.runAsync(() async {
      list = await services.listRepository.create('Hardware Store');
    });
    list.ownerDeviceId = 'some-other-device';

    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
    await settleRealIO(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // popup menu open animation

    expect(find.widgetWithText(PopupMenuItem<String>, 'Share list'), findsNothing);
  });

  // Spec 016, US2, FR-008: the collaborators icon on the AppBar only appears
  // once the list actually has someone besides the owner on it.
  testWidgets('AppBar has no collaborators icon when only the owner is on the list', (tester) async {
    late final HttpServer server;
    late final AppServices services;
    late ShoppingList list;
    await tester.runAsync(() async {
      server = await _startMembersServer(<Map<String, dynamic>>[
        <String, dynamic>{'deviceId': 'this-device', 'label': '', 'isOwner': true, 'joinedAt': '2026-08-01T09:00:00Z'},
      ]);
      services = await _servicesWithMembers(server);
      list = await services.listRepository.create('Hardware Store');
      final String deviceId = (await services.householdRepository.read()).deviceId;
      await services.listRepository.setHouseholdId(list.id, 'household-1', deviceId);
      list = await services.listRepository.getById(list.id);
    });

    await _withRealHttp(() async {
      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
      await settleRealIO(tester);
    });

    expect(find.byIcon(Icons.people), findsNothing);
    await tester.runAsync(() => server.close(force: true));
  });

  testWidgets('AppBar shows a tappable collaborators icon once another member has joined', (tester) async {
    late final HttpServer server;
    late final AppServices services;
    late ShoppingList list;
    await tester.runAsync(() async {
      server = await _startMembersServer(<Map<String, dynamic>>[
        <String, dynamic>{'deviceId': 'this-device', 'label': '', 'isOwner': true, 'joinedAt': '2026-08-01T09:00:00Z'},
        <String, dynamic>{'deviceId': 'device-2', 'label': "Sam's phone", 'isOwner': false, 'joinedAt': '2026-09-05T14:22:00Z'},
      ]);
      services = await _servicesWithMembers(server);
      list = await services.listRepository.create('Hardware Store');
      final String deviceId = (await services.householdRepository.read()).deviceId;
      await services.listRepository.setHouseholdId(list.id, 'household-1', deviceId);
      list = await services.listRepository.getById(list.id);
    });

    await _withRealHttp(() async {
      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
      await settleRealIO(tester);
    });

    expect(find.byIcon(Icons.people), findsOneWidget);

    await _withRealHttp(() async {
      await tester.runAsync(() => tester.tap(find.byIcon(Icons.people)));
      await settleRealIO(tester);
      await tester.pumpAndSettle();
    });

    expect(find.byKey(const Key('fm-collaborators-sheet')), findsOneWidget);
    expect(find.text("Sam's phone"), findsOneWidget);

    await tester.runAsync(() => server.close(force: true));
  });
}
