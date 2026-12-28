import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/feedback/hold_radiate.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/lists_home_page.dart';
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

/// One `AppServices` wired to a fake members server — shares a single
/// `HouseholdRepository` between the app and the test's own seeding step
/// (rather than a second, independent `AppServices()`).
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

/// The page animates forever while a shared list loads, so settle by a fixed span instead.
Future<void> _frames(WidgetTester tester) async {
  for (int i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('shows the fresh-install default list', (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    expect(find.text('My List'), findsOneWidget);
  });

  // Spec 016, US2, FR-008: the collaborators badge on an owned list's row
  // only appears once someone else has actually joined.
  testWidgets('an owned, shared list with only the owner shows no collaborators badge', (tester) async {
    late final HttpServer server;
    late final AppServices services;
    await tester.runAsync(() async {
      server = await _startMembersServer(<Map<String, dynamic>>[
        <String, dynamic>{'deviceId': 'this-device', 'label': '', 'isOwner': true, 'joinedAt': '2026-08-01T09:00:00Z'},
      ]);
      services = await _servicesWithMembers(server);
      final ShoppingList list = (await services.listRepository.getAllOrdered()).first;
      final String deviceId = (await services.householdRepository.read()).deviceId;
      await services.listRepository.setHouseholdId(list.id, 'household-1', deviceId);
    });

    await _withRealHttp(() async {
      await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));
      await settleRealIO(tester);
    });

    expect(find.byIcon(Icons.people), findsNothing);
    await tester.runAsync(() => server.close(force: true));
  });

  testWidgets('an owned, shared list with another member shows the collaborators badge', (tester) async {
    late final HttpServer server;
    late final AppServices services;
    await tester.runAsync(() async {
      server = await _startMembersServer(<Map<String, dynamic>>[
        <String, dynamic>{'deviceId': 'this-device', 'label': '', 'isOwner': true, 'joinedAt': '2026-08-01T09:00:00Z'},
        <String, dynamic>{'deviceId': 'device-2', 'label': "Sam's phone", 'isOwner': false, 'joinedAt': '2026-09-05T14:22:00Z'},
      ]);
      services = await _servicesWithMembers(server);
      final ShoppingList list = (await services.listRepository.getAllOrdered()).first;
      final String deviceId = (await services.householdRepository.read()).deviceId;
      await services.listRepository.setHouseholdId(list.id, 'household-1', deviceId);
    });

    await _withRealHttp(() async {
      await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));
      await settleRealIO(tester);
    });

    expect(find.byIcon(Icons.people), findsOneWidget);
    await tester.runAsync(() => server.close(force: true));
  });

  testWidgets('a member can leave a shared list by holding it, and it goes at once', (tester) async {
    late final HttpServer server;
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      server = await _startMembersServer(<Map<String, dynamic>>[]);
      services = await _servicesWithMembers(server);
      list = await services.listRepository.create('Theirs');
      await services.listRepository.setHouseholdId(list.id, 'household-1', 'owner-device');
    });

    await _withRealHttp(() async {
      await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));
      await settleRealIO(tester);
    });
    expect(find.byKey(Key('lists-home-joined-badge-${list.id}')), findsOneWidget);

    final TestGesture hold = await tester.startGesture(tester.getCenter(find.text('Theirs')));
    await tester.pump(FmHoldRadiate.holdDuration + const Duration(milliseconds: 50));
    await hold.up();
    await _frames(tester);
    await tester.ensureVisible(find.byKey(const Key('fm-edit-list-leave')));
    await tester.tap(find.byKey(const Key('fm-edit-list-leave')));
    await _frames(tester);
    expect(find.text('Leave "Theirs"?'), findsOneWidget);
    await _withRealHttp(() async {
      await tester.tap(find.text('Yes, Leave List'));
      await settleRealIOUntil(tester, () => find.text('You left "Theirs".').evaluate().isNotEmpty && find.text('Theirs').evaluate().isEmpty);
    });
    await _frames(tester);

    expect(find.text('Theirs'), findsNothing);
    expect(find.text('You left "Theirs".'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30)); // let the snackbar and HTTP timers finish
    await tester.runAsync(() => server.close(force: true));
  });
}
