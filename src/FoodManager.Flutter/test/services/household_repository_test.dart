import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/category_repository.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/list_repository.dart';

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  test('a deviceId is generated and persisted on first read', () async {
    final HouseholdRepository repo = HouseholdRepository();

    final info = await repo.read();

    expect(info.deviceId, isNotEmpty);
  });

  test('subsequent reads return the same deviceId', () async {
    final HouseholdRepository repo = HouseholdRepository();

    final first = await repo.read();
    final second = await HouseholdRepository().read();

    expect(second.deviceId, first.deviceId);
  });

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

  // TestWidgetsFlutterBinding installs a global HttpOverrides that makes
  // every dart:io HttpClient return a canned 400 — lift it for the duration
  // of a real network call (mirrors invite_service_test.dart).
  Future<T> withRealHttp<T>(Future<T> Function() body) async {
    final HttpOverrides? previous = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      return await body();
    } finally {
      HttpOverrides.global = previous;
    }
  }

  test('designateVoiceList on a never-shared list sends its items/categories snapshot', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final ShoppingList list = (await listRepository.getAllOrdered()).first;

    Map<String, dynamic>? receivedBody;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      receivedBody = body;
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'householdId': 'household-1', 'name': list.name}));
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final String householdId = await withRealHttp(() => repo.designateVoiceList('id-token', list.id));

    expect(householdId, 'household-1');
    expect(receivedBody, isNotNull);
    expect(receivedBody!['googleIdToken'], 'id-token');
    expect(receivedBody!['householdId'], isNull);
    expect(receivedBody!['listName'], list.name);
    expect(receivedBody!['items'], isA<List<dynamic>>());
    expect(receivedBody!['categories'], isNotEmpty);

    final ShoppingList updated = await listRepository.getById(list.id);
    expect(updated.householdId, 'household-1');

    await server.close(force: true);
  });

  test('designateVoiceList on an already-shared list sends only the householdId', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    final HouseholdRepository seedRepo = HouseholdRepository(listRepository: listRepository);
    final String deviceId = (await seedRepo.read()).deviceId;
    await listRepository.setHouseholdId(list.id, 'existing-household', deviceId);

    Map<String, dynamic>? receivedBody;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      receivedBody = body;
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'householdId': 'existing-household', 'name': list.name}));
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => repo.designateVoiceList('id-token', list.id));

    expect(receivedBody!['householdId'], 'existing-household');
    expect(receivedBody!['listName'], isNull);
    expect(receivedBody!['items'], isNull);

    await server.close(force: true);
  });

  test('fetchVoiceLinkStatus returns the parsed status', () async {
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{
        'email': 'alice@example.com',
        'name': 'Alice',
        'designatedHouseholdId': 'household-1',
        'designatedListName': 'My List',
        'alexaLinked': true,
      }));
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');

    final VoiceLinkStatus status = await withRealHttp(() => repo.fetchVoiceLinkStatus('id-token'));

    expect(status.email, 'alice@example.com');
    expect(status.designatedListName, 'My List');
    expect(status.alexaLinked, isTrue);

    await server.close(force: true);
  });

  test('disconnectAlexa posts the googleIdToken to the disconnect endpoint', () async {
    Map<String, dynamic>? receivedBody;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      receivedBody = body;
      request.response.statusCode = 204;
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');

    await withRealHttp(() => repo.disconnectAlexa('id-token'));

    expect(receivedBody!['googleIdToken'], 'id-token');

    await server.close(force: true);
  });

  test('unlinkVoiceList posts the googleIdToken to the voice-list endpoint', () async {
    Map<String, dynamic>? receivedBody;
    String? receivedPath;
    String? receivedMethod;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      receivedBody = body;
      receivedPath = request.uri.path;
      receivedMethod = request.method;
      request.response.statusCode = 204;
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');

    await withRealHttp(() => repo.unlinkVoiceList('id-token'));

    expect(receivedMethod, 'DELETE');
    expect(receivedPath, '/users/me/voice-list');
    expect(receivedBody!['googleIdToken'], 'id-token');

    await server.close(force: true);
  });
}
