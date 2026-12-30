import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe_filters.dart';
import 'package:food_manager/services/http_recipe_source.dart';
import 'package:food_manager/services/recipe_api_client.dart';
import 'package:food_manager/services/recipe_service.dart';

Map<String, Object?> _json(String id) => <String, Object?>{
      'id': id,
      'title': 'Recipe $id',
      'servings': 2,
      'ingredients': <Object?>[
        <String, Object?>{'quantity': 1.5, 'unit': 'cup', 'name': 'rice'},
        <String, Object?>{'quantity': null, 'unit': null, 'name': 'salt'},
      ],
      'tags': <Object?>['vegan'],
      'imageUrl': null,
      'method': null,
    };

/// Stands in for a connection that fails in a way a local server cannot produce.
class _FailingClient extends RecipeApiClient {
  _FailingClient(this.error) : super(baseUrl: 'http://127.0.0.1');
  final Object error;

  @override
  Future<Object?> send(String method, String path, {Object? body, String? bearer}) async => throw error;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late HttpRecipeSource source;
  final List<Uri> seen = <Uri>[];
  int status = 200;
  Object? body = <String, Object?>{};
  Duration? delay;
  final List<Object> reported = <Object>[];

  setUp(() async {
    HttpOverrides.global = null;
    seen.clear();
    reported.clear();
    status = 200;
    body = <String, Object?>{};
    delay = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      seen.add(request.uri);
      if (delay != null) await Future<void>.delayed(delay!);
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(body is String ? body : jsonEncode(body));
      await request.response.close();
    });
    source = HttpRecipeSource(
      client: RecipeApiClient(baseUrl: 'http://127.0.0.1:${server.port}', timeout: const Duration(milliseconds: 400)),
      onError: (Object e, StackTrace? s, String area) => reported.add(e),
    );
  });

  tearDown(() async => server.close(force: true));

  test('search sends the query, sorted filters and the page, and reads the page back', () async {
    body = <String, Object?>{
      'recipes': <Object?>[_json('a'), _json('b')],
      'hasMore': true,
    };

    final RecipePage page = await source.search(
      query: ' lemon  ',
      filters: const RecipeFilters(mainIngredients: <String>{'pork', 'chicken'}, diets: <String>{'vegan'}),
      page: 2,
      pageSize: 5,
    );

    expect(seen.single.path, '/recipes');
    expect(seen.single.queryParameters, <String, String>{
      'q': 'lemon',
      'main': 'chicken,pork',
      'diet': 'vegan',
      'page': '2',
      'pageSize': '5',
    });
    expect(page.hasMore, isTrue);
    expect(page.recipes.map((r) => r.id), <String>['a', 'b']);
    expect(page.recipes.first.ingredients.first.quantity, 1.5);
    expect(page.recipes.first.ingredients.last.quantity, isNull);
  });

  test('search with no query or filters sends only the paging', () async {
    body = <String, Object?>{'recipes': <Object?>[], 'hasMore': false};

    final RecipePage page = await source.search();

    expect(seen.single.queryParameters, <String, String>{'page': '0', 'pageSize': '10'});
    expect(page.recipes, isEmpty);
    expect(page.hasMore, isFalse);
  });

  test('get returns the recipe, and null for a 404', () async {
    body = _json('a');
    expect((await source.get('a'))!.title, 'Recipe a');
    expect(seen.single.path, '/recipes/a');

    status = 404;
    body = <String, Object?>{'title': 'Recipe not found.'};
    expect(await source.get('zzz'), isNull);
    expect(reported, isEmpty);
  });

  test('a server error is unavailable and reported', () async {
    status = 500;
    await expectLater(source.search(), throwsA(isA<RecipeSourceUnavailable>()));
    expect(reported.single, isA<RecipeApiException>());
  });

  test('a timeout is unavailable and not reported', () async {
    delay = const Duration(seconds: 2);
    await expectLater(source.search(), throwsA(isA<RecipeSourceUnavailable>()));
    expect(reported, isEmpty);
  });

  test('a server that is not there is unavailable and not reported', () async {
    await server.close(force: true);
    await expectLater(source.search(), throwsA(isA<RecipeSourceUnavailable>()));
    await expectLater(source.get('a'), throwsA(isA<RecipeSourceUnavailable>()));
    expect(reported, isEmpty);
  });

  for (final Object error in <Object>[
    const HandshakeException('dropped'),
    const HttpException('Connection closed while receiving data'),
  ]) {
    test('a dropped connection (${error.runtimeType}) is unavailable and not reported', () async {
      source = HttpRecipeSource(
        client: _FailingClient(error),
        onError: (Object e, StackTrace? s, String area) => reported.add(e),
      );
      await expectLater(source.search(), throwsA(isA<RecipeSourceUnavailable>()));
      expect(reported, isEmpty);
    });
  }

  test('an unreadable reply is unavailable and reported', () async {
    body = 'not json at all';
    await expectLater(source.search(), throwsA(isA<RecipeSourceUnavailable>()));
    expect(reported, isNotEmpty);
  });
}
