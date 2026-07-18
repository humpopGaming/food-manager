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
}
