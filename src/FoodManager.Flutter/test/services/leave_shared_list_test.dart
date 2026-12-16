import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/connectivity_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/membership_service.dart';

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  Future<(AppServices, ShoppingList, HttpServer)> joined(int status) async {
    HttpOverrides.global = null;
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      request.response.statusCode = status;
      await request.response.close();
    });
    final HouseholdRepository households = HouseholdRepository();
    final AppServices services = AppServices(
      householdRepositoryOverride: households,
      membershipService: MembershipService(
        householdRepository: households,
        connectivityService: ConnectivityService(),
        baseUrl: 'http://127.0.0.1:${server.port}',
      ),
    );
    final ShoppingList list = await services.listRepository.create('Theirs');
    await services.listRepository.setHouseholdId(list.id, 'household-1', 'owner-device');
    return (services, list, server);
  }

  Future<List<String>> names(AppServices services) async =>
      (await services.listRepository.getAllOrdered()).map((ShoppingList l) => l.name).toList();

  for (final int status in <int>[204, 404]) {
    test('leaving removes the list from this device straight away (HTTP $status)', () async {
      final (AppServices services, _, HttpServer server) = await joined(status);

      await services.leaveSharedList('household-1');

      expect(await names(services), isNot(contains('Theirs')));
      await server.close(force: true);
    });
  }

  test('a failed leave keeps the list', () async {
    final (AppServices services, _, HttpServer server) = await joined(500);

    await expectLater(services.leaveSharedList('household-1'), throwsA(isA<MembershipRequestException>()));

    expect(await names(services), contains('Theirs'));
    await server.close(force: true);
  });
}
