import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/events_client.dart';

void main() {
  test('a successful POST to /events reports the record as delivered', () async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    Map<String, dynamic>? receivedBody;
    server.listen((HttpRequest request) async {
      final String raw = await utf8.decoder.bind(request).join();
      receivedBody = jsonDecode(raw) as Map<String, dynamic>;
      request.response.statusCode = 201;
      await request.response.close();
    });

    final EventsClient client = EventsClient(baseUrl: 'http://127.0.0.1:${server.port}');
    final bool delivered = await client.send('client-error', <String, dynamic>{'message': 'boom'});

    expect(delivered, isTrue);
    expect(receivedBody, isNotNull);
    expect(receivedBody!['type'], 'client-error');
    expect(receivedBody!['payload']['message'], 'boom');

    await server.close(force: true);
  });

  test('a non-2xx response is reported as not delivered', () async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      request.response.statusCode = 400;
      await request.response.close();
    });

    final EventsClient client = EventsClient(baseUrl: 'http://127.0.0.1:${server.port}');
    final bool delivered = await client.send('client-error', <String, dynamic>{});

    expect(delivered, isFalse);

    await server.close(force: true);
  });

  test('a connection failure is reported as not delivered', () async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final int unusedPort = server.port;
    await server.close(force: true);

    final EventsClient client = EventsClient(baseUrl: 'http://127.0.0.1:$unusedPort');
    final bool delivered = await client.send('client-error', <String, dynamic>{});

    expect(delivered, isFalse);
  });

  // Spec 033: the categorisation sender needs to know whether to drop or keep a refused record.
  group('tri-state delivery', () {
    Future<DeliveryResult> result(int status, [String body = '']) async {
      final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((HttpRequest request) async {
        await request.drain<void>();
        request.response.statusCode = status;
        request.response.write(body);
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      return EventsClient(baseUrl: 'http://127.0.0.1:${server.port}')
          .sendWithResult('categorisation-outcome', <String, dynamic>{});
    }

    test('2xx is delivered', () async => expect(await result(201), DeliveryResult.delivered));

    test('a refusal of the record itself is rejected', () async {
      for (final int status in <int>[400, 404, 409, 413, 422]) {
        expect(await result(status), DeliveryResult.rejected, reason: '$status');
      }
      expect(await result(429, '{"error":"sender_daily_cap"}'), DeliveryResult.rejected);
    });

    test('throttling and server trouble are retried', () async {
      for (final int status in <int>[429, 500, 502, 503]) {
        expect(await result(status, '{"message":"Too Many Requests"}'), DeliveryResult.retry, reason: '$status');
      }
    });

    test('no connection is retried', () async {
      final EventsClient client = EventsClient(
          baseUrl: 'http://127.0.0.1:1', httpClientFactory: () => throw const SocketException('offline'));
      expect(await client.sendWithResult('categorisation-outcome', <String, dynamic>{}), DeliveryResult.retry);
    });

    test('postJson posts the body to the given path', () async {
      final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? path;
      String? body;
      server.listen((HttpRequest request) async {
        path = request.uri.path;
        body = await utf8.decoder.bind(request).join();
        request.response.statusCode = 201;
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));

      final DeliveryResult r = await EventsClient(baseUrl: 'http://127.0.0.1:${server.port}')
          .postJson('/categorisation/shared-names', <String, dynamic>{'name': 'Crème fraîche 🥛'});

      expect(r, DeliveryResult.delivered);
      expect(path, '/categorisation/shared-names');
      expect(jsonDecode(body!), <String, dynamic>{'name': 'Crème fraîche 🥛'});
    });
  });
}
