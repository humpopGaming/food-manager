import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/meal_plan.dart';
import 'package:food_manager/services/planner_repository.dart';
import 'package:food_manager/services/recipe_api_client.dart';

class _Seen {
  _Seen(this.method, this.path, this.body, this.authorization);
  final String method;
  final String path;
  final Map<String, dynamic>? body;
  final String? authorization;
}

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
  late HttpPlannerRepository repo;
  final List<_Seen> seen = <_Seen>[];
  final List<Object> reported = <Object>[];
  late int status;
  late Object? body;
  late String? token;
  late bool secondGetIsCurrent;

  setUp(() async {
    HttpOverrides.global = null;
    seen.clear();
    reported.clear();
    status = 200;
    body = null;
    token = 'tok-1';
    secondGetIsCurrent = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      final String raw = await utf8.decoder.bind(request).join();
      seen.add(_Seen(request.method, request.uri.path, raw.isEmpty ? null : jsonDecode(raw) as Map<String, dynamic>,
          request.headers.value(HttpHeaders.authorizationHeader)));
      // After a refused save the client reads the current revision with a GET.
      final bool refusedSaveFollowUp = request.method == 'GET' && secondGetIsCurrent;
      request.response.statusCode = refusedSaveFollowUp ? 200 : status;
      request.response.headers.contentType = ContentType.json;
      final Object? out = refusedSaveFollowUp ? <String, Object?>{'document': null, 'revision': 7} : body;
      if (out != null) request.response.write(jsonEncode(out));
      await request.response.close();
    });
    repo = HttpPlannerRepository(
      client: RecipeApiClient(baseUrl: 'http://127.0.0.1:${server.port}', timeout: const Duration(milliseconds: 400)),
      sessionToken: () async => token,
      onError: (Object e, StackTrace? s, String area) => reported.add(area),
    );
  });

  tearDown(() async => server.close(force: true));

  test('load reads the document and revision with the session token', () async {
    body = <String, Object?>{
      'document': <String, Object?>{
        'config': <String, Object?>{'days': 4},
        'entries': <Object?>[
          <String, Object?>{
            'id': 'e1',
            'date': '2026-10-22',
            'meal': 'dinner',
            'recipeId': 'r1',
            'title': 'Soup',
            'servings': 2
          },
        ],
      },
      'revision': 3,
    };

    final PlannerSnapshot snapshot = await repo.load();

    expect(seen.single.method, 'GET');
    expect(seen.single.path, '/users/me/planner');
    expect(seen.single.authorization, 'Bearer tok-1');
    expect(snapshot.revision, 3);
    expect(snapshot.document.config!.days, 4);
    expect(snapshot.document.entries.single.title, 'Soup');
  });

  test('a new account loads an empty planner at revision 0', () async {
    body = <String, Object?>{'document': null, 'revision': 0};

    final PlannerSnapshot snapshot = await repo.load();

    expect(snapshot.revision, 0);
    expect(snapshot.document.config, isNull);
    expect(snapshot.document.entries, isEmpty);
  });

  test('save sends the document and the revision it was edited from, and returns the new revision', () async {
    body = <String, Object?>{'document': <String, Object?>{}, 'revision': 4};

    final int revision = await repo.save(const PlannerDocument(config: PlannerConfig(days: 2)), 3);

    expect(revision, 4);
    expect(seen.single.method, 'PUT');
    expect(seen.single.body!['baseRevision'], 3);
    expect((seen.single.body!['document'] as Map<String, dynamic>)['config']['days'], 2);
  });

  test('a refused save (409) is a conflict carrying where the planner is now', () async {
    status = 409;
    secondGetIsCurrent = true;

    await expectLater(
      repo.save(const PlannerDocument(), 1),
      throwsA(isA<PlannerConflict>().having((PlannerConflict c) => c.currentRevision, 'currentRevision', 7)),
    );
  });

  test('no session, or a 401, needs a sign-in and sends nothing without one', () async {
    token = null;
    await expectLater(repo.load(), throwsA(isA<PlannerSignInRequired>()));
    expect(seen, isEmpty);

    token = 'tok-1';
    status = 401;
    await expectLater(repo.save(const PlannerDocument(), 0), throwsA(isA<PlannerSignInRequired>()));
    expect(reported, isEmpty);
  });

  test('a server error is unavailable and reported; being offline is unavailable and not reported', () async {
    status = 500;
    await expectLater(repo.load(), throwsA(isA<PlannerUnavailable>()));
    expect(reported, <Object>['planner.load']);

    await server.close(force: true);
    await expectLater(repo.load(), throwsA(isA<PlannerUnavailable>()));
    expect(reported, hasLength(1));
  });

  for (final Object error in <Object>[
    const HandshakeException('dropped'),
    const HttpException('Connection closed while receiving data'),
  ]) {
    test('a dropped connection (${error.runtimeType}) is unavailable and not reported', () async {
      repo = HttpPlannerRepository(
        client: _FailingClient(error),
        sessionToken: () async => token,
        onError: (Object e, StackTrace? s, String area) => reported.add(area),
      );
      await expectLater(repo.load(), throwsA(isA<PlannerUnavailable>()));
      expect(reported, isEmpty);
    });
  }

  test('a reply it cannot read is unavailable and reported', () async {
    body = <String, Object?>{'document': <String, Object?>{}, 'revision': 'not a number'};

    await expectLater(repo.load(), throwsA(isA<PlannerUnavailable>()));
    expect(reported, <Object>['planner.load.parse']);
  });

  test('a document with damaged parts still loads, keeping what can be read', () async {
    body = <String, Object?>{'document': 'not an object', 'revision': 2};

    final PlannerSnapshot snapshot = await repo.load();

    expect(snapshot.revision, 2);
    expect(snapshot.document.entries, isEmpty);
  });
}
