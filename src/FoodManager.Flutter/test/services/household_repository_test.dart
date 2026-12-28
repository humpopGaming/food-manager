import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/category_repository.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/json_store.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/session_token_store.dart';

import '../annotated_item.dart';
import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  test('a deviceId is generated and persisted on first read', () async {
    final HouseholdRepository repo = HouseholdRepository();

    final info = await repo.read();

    expect(info.deviceId, isNotEmpty);
  });

  test('a strong device secret is generated with the deviceId and kept', () async {
    final first = await HouseholdRepository().read();
    final second = await HouseholdRepository().read();

    // 32 random bytes, base64url without padding.
    expect(first.deviceSecret, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    expect(second.deviceSecret, first.deviceSecret);
  });

  test('an install from before device secrets gets one added, keeping its deviceId', () async {
    final first = await HouseholdRepository().read();
    // Simulate the old file shape: a deviceId and no secret.
    await JsonStore(fileName: 'household.json', seedAssetPath: 'assets/data/household.json')
        .update((Map<String, dynamic> doc) async => doc.remove('deviceSecret'));

    final upgraded = await HouseholdRepository().read();

    expect(upgraded.deviceId, first.deviceId);
    expect(upgraded.deviceSecret, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    expect(upgraded.deviceSecret, isNot(first.deviceSecret));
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
    await listRepository.updateItems<void>(list.id, (List<ShoppingItem> items) async {
      items.add(annotatedItem());
    });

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
    expectAnnotations((receivedBody!['items'] as List<dynamic>).single as Map<String, dynamic>);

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

  test('designateVoiceList on a list whose server copy no longer exists (404) re-creates it from the local '
      'list and records the new household', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    final HouseholdRepository seedRepo = HouseholdRepository(listRepository: listRepository);
    final String deviceId = (await seedRepo.read()).deviceId;
    // A list shared against a different server (a prod list opened in a dev build): the id is unknown here.
    await listRepository.setHouseholdId(list.id, 'household-from-elsewhere', deviceId);

    final List<Map<String, dynamic>> received = <Map<String, dynamic>>[];
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      received.add(body);
      request.response.headers.contentType = ContentType.json;
      if (body['householdId'] != null) {
        request.response.statusCode = 404;
        request.response.write(jsonEncode(<String, dynamic>{'title': 'Household not found.', 'status': 404}));
      } else {
        request.response.statusCode = 200;
        request.response.write(jsonEncode(<String, dynamic>{'householdId': 'household-new', 'name': list.name}));
      }
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final String householdId = await withRealHttp(() => repo.designateVoiceList('id-token', list.id));

    expect(householdId, 'household-new');
    expect(received, hasLength(2));
    expect(received.first['householdId'], 'household-from-elsewhere');
    expect(received.last['householdId'], isNull);
    expect(received.last['listName'], list.name);
    expect(received.last['items'], isA<List<dynamic>>());
    expect(received.last['categories'], isNotEmpty);
    expect((await listRepository.getById(list.id)).householdId, 'household-new');

    await server.close(force: true);
  });

  test('designateVoiceList by a non-owner (403) is not "healed": the error surfaces and the list is untouched',
      () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepository = CategoryRepository(listRepository);
    final ShoppingList list = (await listRepository.getAllOrdered()).first;
    final HouseholdRepository seedRepo = HouseholdRepository(listRepository: listRepository);
    final String deviceId = (await seedRepo.read()).deviceId;
    await listRepository.setHouseholdId(list.id, 'someone-elses-household', deviceId);

    int calls = 0;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      calls++;
      request.response.statusCode = 403;
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(
      withRealHttp(() => repo.designateVoiceList('id-token', list.id)),
      throwsA(isA<HouseholdRequestException>().having((HouseholdRequestException e) => e.statusCode, 'status', 403)),
    );
    expect(calls, 1);
    expect((await listRepository.getById(list.id)).householdId, 'someone-elses-household');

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

  // ── spec 012: session-token auth + link-status ────────────────────────────

  test('fetchVoiceLinkStatus parses the extended fields', () async {
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{
        'email': 'alice@example.com',
        'name': 'Alice',
        'designatedHouseholdId': 'household-1',
        'designatedListName': 'My List',
        'alexaLinked': true,
        'signedIn': true,
      }));
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');
    final VoiceLinkStatus status = await withRealHttp(() => repo.fetchVoiceLinkStatus('id-token'));

    expect(status.signedIn, isTrue);
    expect(status.designatedHouseholdId, 'household-1');
    expect(status.isStale, isFalse);

    await server.close(force: true);
  });

  test('fetchVoiceLinkStatus sends a bearer header when a session token is stored', () async {
    String? receivedAuth;
    String? receivedQuery;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      receivedAuth = request.headers.value(HttpHeaders.authorizationHeader);
      receivedQuery = request.uri.query;
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'email': 'a@b.c', 'name': 'A', 'alexaLinked': true, 'signedIn': true}));
      await request.response.close();
    });

    final store = SessionTokenStore(store: _MapSecureStore()..values['alexa_session_token'] = 'bearer-xyz');
    final HouseholdRepository repo =
        HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}', sessionTokenStore: store);

    await withRealHttp(() => repo.fetchVoiceLinkStatus('id-token'));

    expect(receivedAuth, 'Bearer bearer-xyz');
    expect(receivedQuery, isEmpty); // no googleIdToken query param when bearer is used

    await server.close(force: true);
  });

  test('a 401 on the bearer path wipes the stored session token', () async {
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 401;
      await request.response.close();
    });

    final fake = _MapSecureStore()..values['alexa_session_token'] = 'stale-token';
    final store = SessionTokenStore(store: fake);
    final HouseholdRepository repo =
        HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}', sessionTokenStore: store);

    await expectLater(withRealHttp(() => repo.fetchVoiceLinkStatus('id-token')), throwsA(isA<HouseholdRequestException>()));
    expect(await store.readSessionToken(), isNull);

    await server.close(force: true);
  });

  test('linkStatus reads whether Alexa was previously linked (the user disconnected it)', () async {
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(
          <String, dynamic>{'status': 'not_linked', 'signedIn': true, 'alexaLinked': false, 'alexaPreviouslyLinked': true}));
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');
    final result = await withRealHttp(() => repo.linkStatus(googleIdToken: 'id-tok'));

    expect(result.isLinked, isFalse);
    expect(result.alexaPreviouslyLinked, isTrue);
    await server.close(force: true);
  });

  test('linkStatus by identity returns not_linked, then linked with a session token', () async {
    bool linked = false;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(linked
          ? <String, dynamic>{'status': 'linked', 'email': 'a@b.c', 'name': 'A', 'alexaLinked': true, 'signedIn': true, 'sessionToken': 'tok-1', 'voiceListSet': 'auto'}
          : <String, dynamic>{'status': 'not_linked', 'signedIn': true, 'alexaLinked': false}));
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');

    final first = await withRealHttp(() => repo.linkStatus(googleIdToken: 'id-tok'));
    expect(first.isLinked, isFalse);
    expect(first.status, 'not_linked');

    linked = true;
    final second = await withRealHttp(() => repo.linkStatus(googleIdToken: 'id-tok'));
    expect(second.isLinked, isTrue);
    expect(second.sessionToken, 'tok-1');
    expect(second.voiceListSet, 'auto');
    expect(second.voiceLinkStatus!.alexaLinked, isTrue);
    expect(first.alexaPreviouslyLinked, isFalse);

    await server.close(force: true);
  });

  test('linkStatus always sends deviceId, even with no originating list, so the server can '
      'revoke this device\'s prior session token before minting a new one', () async {
    Map<String, dynamic>? received;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      received = body;
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'status': 'not_linked'}));
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');
    await withRealHttp(() => repo.linkStatus(googleIdToken: 'id-tok'));

    expect(received!['deviceId'], isNotEmpty);
    expect(received!.containsKey('originatingListId'), isFalse);

    await server.close(force: true);
  });

  test('F: linkStatus treats a 200 body with no status field as not_linked', () async {
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{})); // empty / partial body
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');
    final result = await withRealHttp(() => repo.linkStatus(googleIdToken: 'id-tok'));

    expect(result.isLinked, isFalse);
    expect(result.status, 'not_linked');

    await server.close(force: true);
  });

  // ── F4: revoked session token must not brick disconnect/unlink/sign-out ────

  Future<void> assertClearsTokenAndRetries(
    Future<void> Function(HouseholdRepository repo) call,
  ) async {
    final List<String?> auths = <String?>[];
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      auths.add(request.headers.value(HttpHeaders.authorizationHeader));
      request.response.statusCode = auths.length == 1 ? 401 : 204;
      await request.response.close();
    });
    final store = SessionTokenStore(store: _MapSecureStore()..values['alexa_session_token'] = 'stale');
    final HouseholdRepository repo =
        HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}', sessionTokenStore: store);

    await withRealHttp(() => call(repo));

    expect(auths, <String?>['Bearer stale', null]);
    expect(await store.readSessionToken(), isNull);
    await server.close(force: true);
  }

  test('disconnectAlexa clears a revoked session token and retries unauthenticated', () =>
      assertClearsTokenAndRetries((HouseholdRepository repo) => repo.disconnectAlexa('id-token')));

  test('unlinkVoiceList clears a revoked session token and retries unauthenticated', () =>
      assertClearsTokenAndRetries((HouseholdRepository repo) => repo.unlinkVoiceList('id-token')));

  test('signOut clears a revoked session token and retries unauthenticated', () =>
      assertClearsTokenAndRetries((HouseholdRepository repo) => repo.signOut(googleIdToken: 'id-token')));

  // ── spec 020: account deletion ─────────────────────────────────────────────

  test('deleteAccount sends DELETE /users/me with the googleIdToken and wipes the session token', () async {
    String? method;
    String? path;
    Map<String, dynamic>? receivedBody;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      method = request.method;
      path = request.uri.path;
      receivedBody = body;
      request.response.statusCode = 204;
      await request.response.close();
    });
    final store = SessionTokenStore(store: _MapSecureStore()..values['alexa_session_token'] = 'live');
    final HouseholdRepository repo =
        HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}', sessionTokenStore: store);

    await withRealHttp(() => repo.deleteAccount('id-token'));

    expect(method, 'DELETE');
    expect(path, '/users/me');
    expect(receivedBody!['googleIdToken'], 'id-token');
    expect(await store.readSessionToken(), isNull);
    await server.close(force: true);
  });

  test('deleteAccount clears a revoked session token and retries unauthenticated', () =>
      assertClearsTokenAndRetries((HouseholdRepository repo) => repo.deleteAccount('id-token')));

  test('deleteAccount keeps the session token and throws when the server fails, so it can be retried', () async {
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 503;
      await request.response.close();
    });
    final store = SessionTokenStore(store: _MapSecureStore()..values['alexa_session_token'] = 'live');
    final HouseholdRepository repo =
        HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}', sessionTokenStore: store);

    await expectLater(
      withRealHttp(() => repo.deleteAccount('id-token')),
      throwsA(isA<HouseholdRequestException>().having((HouseholdRequestException e) => e.statusCode, 'status', 503)),
    );

    expect(await store.readSessionToken(), 'live');
    await server.close(force: true);
  });

  test('deleteHousehold sends DELETE /households/{id} with the deviceId as a query parameter', () async {
    String? method;
    String? path;
    String? deviceId;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      method = request.method;
      path = request.uri.path;
      deviceId = request.uri.queryParameters['deviceId'];
      request.response.statusCode = 204;
      await request.response.close();
    });
    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');

    await withRealHttp(() => repo.deleteHousehold('house-1', 'device a/1'));

    expect(method, 'DELETE');
    expect(path, '/households/house-1');
    expect(deviceId, 'device a/1');
    await server.close(force: true);
  });

  test('linkStatus maps a transport error to status "error"', () async {
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 500;
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');
    final result = await withRealHttp(() => repo.linkStatus(googleIdToken: 'id-tok'));

    expect(result.status, 'error');
    expect(result.isLinked, isFalse);

    await server.close(force: true);
  });

  test('linkStatus keeps the HTTP status of a failed poll so the caller can tell a server fault '
      'from a rejected sign-in', () async {
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 401;
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');
    final result = await withRealHttp(() => repo.linkStatus(googleIdToken: 'id-tok'));

    expect(result.status, 'error');
    expect(result.httpStatus, 401);

    await server.close(force: true);
  });

  test('linkStatusByAccount keeps the HTTP status of a failed poll', () async {
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      request.response.statusCode = 503;
      await request.response.close();
    });
    final SessionTokenStore store = SessionTokenStore(store: _MapSecureStore());
    await store.writeSessionToken('tok');

    final HouseholdRepository repo =
        HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}', sessionTokenStore: store);
    final result = await withRealHttp(() => repo.linkStatusByAccount());

    expect(result.status, 'error');
    expect(result.httpStatus, 503);

    await server.close(force: true);
  });

  test('linkStatus POSTs the id token in the body, never the query string (F5)', () async {
    String? method;
    String? path;
    String? query;
    Map<String, dynamic>? received;
    final HttpServer server = await startServer((HttpRequest request, Map<String, dynamic> body) async {
      method = request.method;
      path = request.uri.path;
      query = request.uri.query;
      received = body;
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<String, dynamic>{'status': 'not_linked'}));
      await request.response.close();
    });

    final HouseholdRepository repo = HouseholdRepository(baseUrl: 'http://127.0.0.1:${server.port}');
    await withRealHttp(() => repo.linkStatus(
          googleIdToken: 'id-tok',
          originatingListId: 'list-1',
          originatingListName: 'Groceries',
        ));

    expect(method, 'POST');
    expect(path, '/link-status/poll');
    expect(query, isEmpty);
    expect(received!['googleIdToken'], 'id-tok');
    expect(received!['originatingListId'], 'list-1');
    // The owner is identified by deviceId so the originating list can be auto-designated.
    expect(received!['deviceId'], isNotEmpty);

    await server.close(force: true);
  });
}

class _MapSecureStore implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}
