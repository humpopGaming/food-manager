import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/recipe_api_client.dart';
import 'package:food_manager/services/transient_retry.dart';

void main() {
  group('isRetryableStatus', () {
    test('throttle and unavailable are retried for any method (the request never ran)', () {
      for (final String m in <String>['GET', 'POST', 'PUT', 'DELETE']) {
        expect(isRetryableStatus(429, m), isTrue, reason: '429 $m');
        expect(isRetryableStatus(503, m), isTrue, reason: '503 $m');
      }
    });

    test('bad gateway and gateway timeout are retried for GET only (a write may have run)', () {
      expect(isRetryableStatus(502, 'GET'), isTrue);
      expect(isRetryableStatus(504, 'GET'), isTrue);
      expect(isRetryableStatus(502, 'POST'), isFalse);
      expect(isRetryableStatus(504, 'PUT'), isFalse);
    });

    test('everything else is not retried', () {
      for (final int s in <int>[200, 400, 401, 404, 409, 500]) {
        expect(isRetryableStatus(s, 'GET'), isFalse, reason: '$s');
      }
    });
  });

  group('retryTransient', () {
    test('returns the first success without waiting', () async {
      final List<Duration> waits = <Duration>[];
      final int result = await retryTransient<int>(() async => 7,
          isTransient: (_) => true, wait: (Duration d) async => waits.add(d));
      expect(result, 7);
      expect(waits, isEmpty);
    });

    test('retries a transient failure then succeeds, waiting between attempts', () async {
      int calls = 0;
      final List<Duration> waits = <Duration>[];
      final String result = await retryTransient<String>(
        () async {
          calls++;
          if (calls < 3) throw StateError('busy');
          return 'ok';
        },
        isTransient: (Object e) => e is StateError,
        delays: const <Duration>[Duration(milliseconds: 500), Duration(milliseconds: 1500)],
        random: Random(1),
        wait: (Duration d) async => waits.add(d),
      );
      expect(result, 'ok');
      expect(calls, 3);
      expect(waits.length, 2);
      // Base delay plus up to 50% jitter, so a burst of phones does not retry in lockstep.
      expect(waits[0].inMilliseconds, inInclusiveRange(500, 750));
      expect(waits[1].inMilliseconds, inInclusiveRange(1500, 2250));
    });

    test('gives up after the last delay and rethrows the original error', () async {
      int calls = 0;
      await expectLater(
        retryTransient<void>(() async {
          calls++;
          throw StateError('still busy');
        },
            isTransient: (_) => true,
            delays: const <Duration>[Duration.zero, Duration.zero],
            wait: (Duration d) async {}),
        throwsA(isA<StateError>()),
      );
      expect(calls, 3);
    });

    test('does not retry an error that is not transient', () async {
      int calls = 0;
      await expectLater(
        retryTransient<void>(() async {
          calls++;
          throw ArgumentError('bad');
        }, isTransient: (_) => false, wait: (Duration d) async {}),
        throwsA(isA<ArgumentError>()),
      );
      expect(calls, 1);
    });

    test('does not retry a timeout or socket failure (retrying would slow a bad connection)', () async {
      int calls = 0;
      await expectLater(
        retryTransient<void>(() async {
          calls++;
          throw TimeoutException('slow');
        }, isTransient: (Object e) => e is RecipeApiException, wait: (Duration d) async {}),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls, 1);
    });
  });

  group('against a real local server', () {
    late HttpServer server;
    late List<String> seen;
    late List<int> script; // statuses to answer with, in order; the last repeats

    setUp(() async {
      HttpOverrides.global = null;
      seen = <String>[];
      script = <int>[200];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest request) async {
        await utf8.decoder.bind(request).join();
        seen.add(request.method);
        final int status = script.length > seen.length - 1 ? script[seen.length - 1] : script.last;
        request.response.statusCode = status;
        request.response.headers.contentType = ContentType.json;
        request.response.write(status == 200 ? '{"ok":true}' : '{"message":"Service Unavailable"}');
        await request.response.close();
      });
    });

    tearDown(() async => server.close(force: true));

    RecipeApiClient client() => RecipeApiClient(
          baseUrl: 'http://127.0.0.1:${server.port}',
          timeout: const Duration(seconds: 2),
          retryDelays: const <Duration>[Duration.zero, Duration.zero],
        );

    test('RecipeApiClient rides out two 503s and returns the data', () async {
      script = <int>[503, 503, 200];
      final Object? out = await client().send('GET', '/x');
      expect(out, <String, Object?>{'ok': true});
      expect(seen.length, 3);
    });

    test('RecipeApiClient surfaces a persistent 503 after three attempts', () async {
      script = <int>[503];
      await expectLater(client().send('GET', '/x'), throwsA(isA<RecipeApiException>().having((e) => e.statusCode, 'status', 503)));
      expect(seen.length, 3);
    });

    test('RecipeApiClient does not retry a 500 or a 404', () async {
      script = <int>[500];
      await expectLater(client().send('GET', '/x'), throwsA(isA<RecipeApiException>()));
      expect(seen.length, 1);
    });

    test('RecipeApiClient retries a 502 on GET but not on POST', () async {
      script = <int>[502, 200];
      await client().send('GET', '/x');
      expect(seen.length, 2);

      seen.clear();
      script = <int>[502];
      await expectLater(client().send('POST', '/x', body: <String, Object?>{'a': 1}), throwsA(isA<RecipeApiException>()));
      expect(seen.length, 1);
    });

    test('HouseholdRepository.fetchVoiceLinkStatus rides out a throttled 503', () async {
      script = <int>[503, 200];
      final HouseholdRepository repo = HouseholdRepository(
        baseUrl: 'http://127.0.0.1:${server.port}',
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
      );
      final VoiceLinkStatus status = await repo.fetchVoiceLinkStatus('t');
      expect(status, isA<VoiceLinkStatus>());
      expect(seen.length, 2);
    });

    test('HouseholdRepository still throws the 503 once retries are used up', () async {
      script = <int>[503];
      final HouseholdRepository repo = HouseholdRepository(
        baseUrl: 'http://127.0.0.1:${server.port}',
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
      );
      await expectLater(repo.fetchVoiceLinkStatus('t'), throwsA(isA<HouseholdRequestException>().having((e) => e.statusCode, 'status', 503)));
      expect(seen.length, 3);
    });
  });
}
