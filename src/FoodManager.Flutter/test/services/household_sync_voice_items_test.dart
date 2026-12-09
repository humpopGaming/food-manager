import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/category_correction.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/household_sync_service.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/outbox_repository.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import '../test_support.dart';

const String _dairy = '00000000-0001-0001-0001-000000000000';

/// Only "Eggs" itself matches "Eggs", so nothing but the user's correction can decide.
class _EggsOnlyEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => text == 'Eggs' ? <double>[1, 0] : <double>[0, 1];
}

/// The server stores voice Items Uncategorised; the app files them when it syncs (#123).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late OutboxRepository outbox;
  late ShoppingListRepository repository;
  late ListRepository listRepository;
  late HttpServer server;
  late List<Map<String, dynamic>> serverItems;
  late List<String> puts;
  late List<Map<String, dynamic>> putBodies;
  late int putStatus;
  late List<String> asked;
  late List<String> errors;

  Map<String, dynamic> serverItem(String id, String name, {String source = 'Voice', String? categoryId}) =>
      <String, dynamic>{
        'id': id,
        'name': name,
        'quantity': null,
        'unit': null,
        'categoryId': categoryId ?? kUncategorizedId,
        'source': source,
        'isPurchased': false,
        'createdAt': '2026-01-01T00:00:00Z',
        'updatedAt': '2026-01-01T00:00:00Z',
      };

  setUp(() async {
    await createTempDocumentsDir();
    outbox = OutboxRepository();
    listRepository = ListRepository();
    final ShoppingList seeded = (await listRepository.getAllOrdered()).first;
    repository = ShoppingListRepository(listId: seeded.id, listRepository: listRepository);
    serverItems = <Map<String, dynamic>>[serverItem('eggs', 'Eggs')];
    puts = <String>[];
    putBodies = <Map<String, dynamic>>[];
    putStatus = 200;
    asked = <String>[];
    errors = <String>[];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      final String body = await utf8.decoder.bind(request).join();
      if (request.method == 'GET') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(serverItems));
      } else {
        puts.add('${request.method} ${request.uri.path}');
        putBodies.add(jsonDecode(body) as Map<String, dynamic>);
        request.response.statusCode = putStatus;
      }
      await request.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  HouseholdSyncService service({Future<String> Function(String name)? categorise, String? baseUrl}) =>
      HouseholdSyncService(
        outboxRepository: outbox,
        householdRepository: HouseholdRepository(),
        listRepository: listRepository,
        baseUrl: baseUrl ?? 'http://127.0.0.1:${server.port}',
        categoriseVoiceItem: categorise ??
            (String name) async {
              asked.add(name);
              return name == 'Eggs' ? _dairy : kUncategorizedId;
            },
        onError: (Object error, StackTrace? stack, String area) => errors.add(area),
      );

  Future<T> withRealHttp<T>(Future<T> Function() body) async {
    final HttpOverrides? previous = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      return await body();
    } finally {
      HttpOverrides.global = previous;
    }
  }

  Future<void> sync(HouseholdSyncService s) => withRealHttp(() async {
        await s.reconcile('house-1', repository);
        await s.categoriseVoiceItems('house-1', repository);
      });

  Future<Map<String, String>> localCategories() async =>
      <String, String>{for (final ShoppingItem i in await repository.getAll()) i.id: i.categoryId};

  test('a voice Item is filed locally and the Category is sent to the server', () async {
    await sync(service());

    expect(await localCategories(), <String, String>{'eggs': _dairy});
    // Only the Category is sent, so this background write can't undo anyone's newer change.
    expect(puts, <String>['POST /households/house-1/items/eggs/category']);
    expect(putBodies.single.keys.toSet(), <String>{'deviceId', 'categoryId', 'name'});
    expect(putBodies.single['categoryId'], _dairy);
    expect(await outbox.list(), isEmpty);
  });

  test('the caller is told about the new Category before it is sent', () async {
    final HouseholdSyncService s = service();
    final List<String> order = <String>[];

    await withRealHttp(() async {
      await s.reconcile('house-1', repository);
      await s.categoriseVoiceItems('house-1', repository, onCategorised: () async {
        order.add('told, ${puts.length} sent');
      });
    });

    expect(order, <String>['told, 0 sent']);
    expect(puts, hasLength(1));
  });

  test('the caller is told after each Item, not only once all are categorised', () async {
    serverItems = <Map<String, dynamic>>[serverItem('eggs', 'Eggs'), serverItem('more', 'Eggs')];
    final HouseholdSyncService s = service();
    final List<int> askedWhenTold = <int>[];

    await withRealHttp(() async {
      await s.reconcile('house-1', repository);
      await s.categoriseVoiceItems('house-1', repository, onCategorised: () async {
        askedWhenTold.add(asked.length);
      });
    });

    expect(askedWhenTold, <int>[1, 2]);
  });

  test('reconcile() alone returns without waiting on categorisation', () async {
    await withRealHttp(() => service().reconcile('house-1', repository));

    expect(asked, isEmpty);
    expect(await localCategories(), <String, String>{'eggs': kUncategorizedId});
  });

  test('dropping a household\'s queue drops a waiting categorisation too', () async {
    putStatus = 503;
    final HouseholdSyncService s = service();
    await sync(s);

    await s.discardPendingFor('house-1');

    expect(await outbox.list(), isEmpty);
  });

  test('typed, already categorised and unsure Items are left alone', () async {
    serverItems = <Map<String, dynamic>>[
      serverItem('typed', 'Eggs', source: 'Manual'),
      serverItem('filed', 'Eggs', categoryId: 'chosen'),
      serverItem('unsure', 'Thingamajig'),
    ];

    await sync(service());

    expect(await localCategories(), <String, String>{
      'typed': kUncategorizedId,
      'filed': 'chosen',
      'unsure': kUncategorizedId,
    });
    expect(asked, <String>['Thingamajig']);
    expect(puts, isEmpty);
    expect(await outbox.list(), isEmpty);
  });

  test('when the send fails, the filing stays and is queued only once', () async {
    putStatus = 503;
    final HouseholdSyncService s = service();

    await sync(s);
    await sync(s);

    expect(await localCategories(), <String, String>{'eggs': _dairy});
    expect(await outbox.list(), hasLength(1));
  });

  test('a change still waiting to be sent wins over a new guess', () async {
    putStatus = 503;
    final HouseholdSyncService s = service();
    await s.enqueueUpdate(
      'house-1',
      ShoppingItem.fromJson(serverItem('eggs', 'Eggs', categoryId: kUncategorizedId)),
    );

    await sync(s);

    expect(await localCategories(), <String, String>{'eggs': kUncategorizedId});
    expect(asked, isEmpty);
    expect(await outbox.list(), hasLength(1));
  });

  test('the real wiring uses this phone\'s own Categories and corrections', () async {
    final AppServices services = AppServices(embedder: _EggsOnlyEmbedder());
    final Category corner = await services.categoryRepository
        .add(Category(id: 'corner', name: 'Egg corner', isSystemDefault: false, createdAt: DateTime.now()));
    await services.correctionService.record(CategoryCorrection(
      itemName: 'Eggs',
      originalCategoryId: kUncategorizedId,
      correctedCategoryId: corner.id,
      timestamp: DateTime.now().toUtc(),
      embedding: <double>[1, 0],
    ));
    await repository.saveAll(<ShoppingItem>[ShoppingItem.fromJson(serverItem('eggs', 'Eggs'))]);

    await services.householdSyncService.categoriseVoiceItems('house-1', repository);

    expect(await localCategories(), <String, String>{'eggs': corner.id});
  });

  test('an Item whose delete is still waiting to be sent is not written back', () async {
    final HouseholdSyncService s = service();
    await s.enqueueDelete('house-1', 'eggs');

    await sync(s);

    expect(puts, isEmpty);
    expect((await outbox.list()).map((r) => r.type), <String>['shopping-item-delete']);
  });

  test('a categorisation failure leaves the sync working and is reported', () async {
    await sync(service(categorise: (String name) async => throw StateError('model gone')));

    expect(await localCategories(), <String, String>{'eggs': kUncategorizedId});
    expect(errors, <String>['categorization.voice_item']);
  });

  test('offline, the Item is still categorised and the change waits in the queue', () async {
    await repository.saveAll(<ShoppingItem>[ShoppingItem.fromJson(serverItem('eggs', 'Eggs'))]);

    await sync(service(baseUrl: 'http://127.0.0.1:1'));

    expect(await localCategories(), <String, String>{'eggs': _dairy});
    expect(await outbox.list(), hasLength(1));
  });
}
