import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/services/http_my_recipes_repository.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/recipe_api_client.dart';

Recipe _r(String id, [String? title]) => Recipe(
    id: id,
    title: title ?? 'Recipe $id',
    servings: 2,
    ingredients: const <RecipeIngredient>[RecipeIngredient(quantity: 1, unit: 'cup', name: 'rice')]);

class _Seen {
  _Seen(this.method, this.path, this.body, this.authorization);
  final String method;
  final String path;
  final Map<String, dynamic>? body;
  final String? authorization;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late InMemoryMyRecipesRepository local;
  late HttpMyRecipesRepository repo;
  final List<_Seen> seen = <_Seen>[];
  final List<Object> reported = <Object>[];
  int status = 200;
  Object? body;
  String? token;

  setUp(() async {
    HttpOverrides.global = null;
    seen.clear();
    reported.clear();
    status = 200;
    body = null;
    token = 'tok-1';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      final String raw = await utf8.decoder.bind(request).join();
      seen.add(_Seen(request.method, request.uri.path, raw.isEmpty ? null : jsonDecode(raw) as Map<String, dynamic>,
          request.headers.value(HttpHeaders.authorizationHeader)));
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      if (body != null) request.response.write(jsonEncode(body));
      await request.response.close();
    });
    local = InMemoryMyRecipesRepository();
    repo = HttpMyRecipesRepository(
      client: RecipeApiClient(baseUrl: 'http://127.0.0.1:${server.port}', timeout: const Duration(milliseconds: 400)),
      sessionToken: () async => token,
      local: local,
      onError: (Object e, StackTrace? s, String area) => reported.add(e),
    );
  });

  tearDown(() async => server.close(force: true));

  test('saving sends the recipe with the session token, then keeps a local copy', () async {
    await repo.saveOwn(_r('o1', 'Mine'));

    expect(seen.single.method, 'PUT');
    expect(seen.single.path, '/users/me/recipes/o1');
    expect(seen.single.authorization, 'Bearer tok-1');
    expect(seen.single.body!['title'], 'Mine');
    expect(repo.own.value.single.id, 'o1');
    expect(repo.isOwn('o1'), isTrue);
  });

  test('a failed save throws and leaves the local copy as it was', () async {
    status = 503;
    await expectLater(repo.saveOwn(_r('o1')), throwsA(isA<RecipeApiException>()));
    expect(repo.own.value, isEmpty);

    await server.close(force: true);
    await expectLater(repo.saveOwn(_r('o2')), throwsA(anyOf(isA<SocketException>(), isA<TimeoutException>())));
    expect(repo.own.value, isEmpty);
  });

  test('favouriting and unfavouriting call the server, then update the copy', () async {
    await repo.setFavourite(_r('i1'), true);
    expect(seen.last.method, 'PUT');
    expect(seen.last.path, '/users/me/favourite-recipes/i1');
    expect(repo.isFavourite('i1'), isTrue);

    await repo.setFavourite(_r('i1'), false);
    expect(seen.last.method, 'DELETE');
    expect(repo.isFavourite('i1'), isFalse);
  });

  test('deleting an own recipe calls the server, then removes the copy', () async {
    await repo.saveOwn(_r('o1'));
    await repo.deleteOwn('o1');

    expect(seen.last.method, 'DELETE');
    expect(seen.last.path, '/users/me/recipes/o1');
    expect(repo.own.value, isEmpty);
  });

  test('changes need a session token and send nothing without one', () async {
    token = null;

    await expectLater(repo.saveOwn(_r('o1')), throwsA(isA<RecipeSignInRequired>()));
    await expectLater(repo.setFavourite(_r('i1'), true), throwsA(isA<RecipeSignInRequired>()));
    await expectLater(repo.deleteOwn('o1'), throwsA(isA<RecipeSignInRequired>()));

    expect(seen, isEmpty);
  });

  test('refresh replaces the copy with the account\'s recipes and favourites', () async {
    await local.saveOwn(_r('stale'));
    body = <String, Object?>{
      'own': <Object?>[_r('o1').toJson()],
      'favourites': <Object?>[_r('f1').toJson(), _r('f2').toJson()],
    };

    await repo.refresh();

    expect(seen.single.path, '/users/me/recipes');
    expect(seen.single.authorization, 'Bearer tok-1');
    expect(repo.own.value.map((Recipe r) => r.id), <String>['o1']);
    expect(repo.favourites.value.map((Recipe r) => r.id), <String>['f1', 'f2']);
    expect(repo.hasAny, isTrue);
  });

  test('refresh is quiet: signed out sends nothing, offline or failing keeps the copy, only real faults report',
      () async {
    await local.saveOwn(_r('keep'));

    token = null;
    await repo.refresh();
    expect(seen, isEmpty);

    token = 'tok-1';
    status = 401;
    await repo.refresh();
    expect(reported, isEmpty);

    status = 500;
    await repo.refresh();
    expect(reported.single, isA<RecipeApiException>());

    await server.close(force: true);
    await repo.refresh();
    expect(reported, hasLength(1));

    expect(repo.own.value.map((Recipe r) => r.id), <String>['keep']);
  });

  test('refresh over a failed TLS handshake is offline, not a fault (#149)', () async {
    repo = HttpMyRecipesRepository(
      client: RecipeApiClient(baseUrl: 'http://127.0.0.1:${server.port}'),
      sessionToken: () async => throw const HandshakeException('dropped'),
      local: local,
      onError: (Object e, StackTrace? s, String area) => reported.add(e),
    );

    await repo.refresh();

    expect(reported, isEmpty);
  });

  test('clearLocal forgets the copy without calling the server', () async {
    await local.saveOwn(_r('o1'));
    await local.setFavourite(_r('f1'), true);

    await repo.clearLocal();

    expect(repo.hasAny, isFalse);
    expect(seen, isEmpty);
  });
}
