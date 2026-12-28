import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/household_sync_service.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/outbox_repository.dart';

import '../test_support.dart';

/// Leaving a shared list takes it off this phone at once. Telling the server happens behind, from
/// the outbox, and is retried until it arrives.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  late HttpServer server;
  late AppServices services;
  late OutboxRepository outbox;
  late List<String> requests;
  int status = 204;
  Completer<void>? hold;

  setUp(() async {
    HttpOverrides.global = null;
    requests = <String>[];
    status = 204;
    hold = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      await request.drain<void>();
      requests.add('${request.method} ${request.uri.path}');
      await hold?.future;
      request.response.statusCode = status;
      await request.response.close();
    });
    final HouseholdRepository households = HouseholdRepository();
    outbox = OutboxRepository();
    services = AppServices(
      householdRepositoryOverride: households,
      householdSyncServiceOverride: HouseholdSyncService(
        outboxRepository: outbox,
        householdRepository: households,
        listRepository: ListRepository(),
        baseUrl: 'http://127.0.0.1:${server.port}',
      ),
    );
    final ShoppingList list = await services.listRepository.create('Theirs');
    await services.listRepository.setHouseholdId(list.id, 'household-1', 'owner-device');
  });

  tearDown(() => server.close(force: true));

  Future<List<String>> names() async =>
      (await services.listRepository.getAllOrdered()).map((ShoppingList l) => l.name).toList();

  Future<int> queuedLeaves() async => (await outbox.list()).where((r) => r.type == typeLeave).length;

  test('the list goes at once, without waiting for the server', () async {
    hold = Completer<void>(); // a server that has not answered yet

    await services.leaveSharedList('household-1').timeout(const Duration(seconds: 2));

    expect(await names(), isNot(contains('Theirs')));
    hold!.complete();
  });

  for (final int answer in <int>[204, 403, 404]) {
    test('the queued leave is finished with on HTTP $answer', () async {
      status = answer;

      await services.leaveSharedList('household-1');
      await services.householdSyncService.flush();

      expect(requests, contains('DELETE /households/household-1/members/me'));
      expect(await queuedLeaves(), 0);
    });
  }

  test('a server error keeps the leave queued, and a later send delivers it', () async {
    status = 500;
    await services.leaveSharedList('household-1');
    await services.householdSyncService.flush();
    expect(await names(), isNot(contains('Theirs')));
    expect(await queuedLeaves(), 1);

    status = 204;
    await services.householdSyncService.flush();

    expect(await queuedLeaves(), 0);
  });

  test('joining the same list again drops a leave that was never sent', () async {
    status = 500;
    await services.leaveSharedList('household-1');
    await services.householdSyncService.flush();

    await services.householdSyncService.cancelPendingLeave('household-1');

    expect(await queuedLeaves(), 0);
  });

  test('a leave queued before the phone took a new identity is dropped, not sent', () async {
    status = 500;
    await services.leaveSharedList('household-1');
    await services.householdSyncService.flush();
    await services.householdRepository.resetIdentity();
    requests.clear();

    await services.householdSyncService.flush();

    expect(requests, isEmpty);
    expect(await queuedLeaves(), 0);
  });
}
