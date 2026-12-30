import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/connectivity_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/membership_service.dart';

import '../test_support.dart';

Map<String, dynamic> _member(String id, String label, {bool owner = false}) => <String, dynamic>{
      'memberId': id,
      'label': label,
      'isOwner': owner,
      'isYou': owner,
      'joinedAt': '2026-08-01T09:00:00Z',
    };

/// The owner opens [page]'s collaborators sheet for a list with two other people and removes the
/// first. [deleteStatus] answers the DELETE; [rereadStatus] answers every members read after it.
Future<void> removeFirstMember(
  WidgetTester tester, {
  required Widget Function(AppServices services, ShoppingList list) page,
  required int deleteStatus,
  required int rereadStatus,
}) async {
  // TestWidgetsFlutterBinding answers every HttpClient call itself; lift that for the fake server.
  final HttpOverrides? previous = HttpOverrides.current;
  HttpOverrides.global = null;
  addTearDown(() => HttpOverrides.global = previous);

  late final HttpServer server;
  late final AppServices services;
  late ShoppingList list;
  bool removed = false;
  await tester.runAsync(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      if (request.method == 'DELETE') {
        removed = true;
        request.response.statusCode = deleteStatus;
      } else {
        request.response.statusCode = removed ? rereadStatus : 200;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<Map<String, dynamic>>[
          _member('me', '', owner: true),
          _member('member-2', "Sam's phone"),
          _member('member-3', "Jordan's tablet"),
        ]));
      }
      await request.response.close();
    });
    final HouseholdRepository householdRepository = HouseholdRepository();
    services = AppServices(
      householdRepositoryOverride: householdRepository,
      membershipService: MembershipService(
        householdRepository: householdRepository,
        connectivityService: ConnectivityService(),
        baseUrl: 'http://127.0.0.1:${server.port}',
      ),
    );
    list = (await services.listRepository.getAllOrdered()).first;
    final String deviceId = (await householdRepository.read()).deviceId;
    await services.listRepository.setHouseholdId(list.id, 'household-1', deviceId);
    list = await services.listRepository.getById(list.id);
  });

  await pumpWithRealIO(tester, MaterialApp(home: page(services, list)));
  await settleRealIO(tester);
  await tester.tap(find.byIcon(Icons.people));
  await settleRealIOUntil(tester, () => find.text("Sam's phone").evaluate().isNotEmpty);
  await tester.pump(const Duration(milliseconds: 500)); // sheet open animation

  await tester.tap(find.byKey(const Key('fm-collaborators-sheet-remove-member-2')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500)); // confirm dialog
  await tester.tap(find.text("Yes, Remove Sam's phone"));
  await settleRealIO(tester, cycles: 120);

  expect(removed, isTrue);
  await tester.runAsync(() => server.close(force: true));
}
