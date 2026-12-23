import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/outbox_record.dart';
import 'package:food_manager/services/categorisation_telemetry_sender.dart';
import 'package:food_manager/services/events_client.dart';
import 'package:food_manager/services/outbox_repository.dart';

import '../test_support.dart';

class _Client extends EventsClient {
  _Client() : super(baseUrl: 'http://unused');

  final List<String> sent = <String>[];
  DeliveryResult Function(Map<String, dynamic>) answer = (_) => DeliveryResult.delivered;
  Completer<void>? gate;

  Future<DeliveryResult> _take(String route, Map<String, dynamic> payload) async {
    sent.add('$route:${payload['n']}');
    await gate?.future;
    return answer(payload);
  }

  @override
  Future<DeliveryResult> sendWithResult(String type, Map<String, dynamic> payload) => _take(type, payload);

  @override
  Future<DeliveryResult> postJson(String path, Map<String, dynamic> body) => _take(path, body);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late OutboxRepository outbox;
  late _Client client;
  late List<Object> errors;

  setUp(() async {
    await createTempDocumentsDir();
    outbox = OutboxRepository();
    client = _Client();
    errors = <Object>[];
  });

  CategorisationTelemetrySender sender({Future<bool> Function(String type)? allowed, DateTime Function()? now}) =>
      CategorisationTelemetrySender(
        outbox: outbox,
        client: client,
        allowed: allowed,
        now: now,
        onError: (Object e, StackTrace? s, String c) => errors.add(e),
      );

  Future<List<String>> left() async =>
      <String>[for (final OutboxRecord r in await outbox.list()) '${r.type}:${r.payload['n']}'];

  test('sends only the two telemetry types, each to its own route', () async {
    await outbox.enqueue('client-error', <String, dynamic>{'n': 1});
    await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': 2});
    await outbox.enqueue('categorisation-shared-name', <String, dynamic>{'n': 3});

    await sender().flush();

    expect(client.sent, <String>['categorisation-outcome:2', '/categorisation/shared-names:3']);
    expect(await left(), <String>['client-error:1']);
  });

  test('a rejected record is dropped; a retry keeps it and stops', () async {
    for (int i = 1; i <= 3; i++) {
      await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': i});
    }
    client.answer = (Map<String, dynamic> p) => p['n'] == 1 ? DeliveryResult.rejected : DeliveryResult.retry;

    await sender().flush();

    expect(client.sent, hasLength(2));
    expect(await left(), <String>['categorisation-outcome:2', 'categorisation-outcome:3']);
    expect(errors, isEmpty);
  });

  test('only one flush runs at a time, and a record queued meanwhile still goes', () async {
    await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': 1});
    client.gate = Completer<void>();
    final CategorisationTelemetrySender s = sender();

    final Future<void> first = s.flush();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': 2});
    final Future<void> second = s.flush();
    client.gate!.complete();
    await Future.wait(<Future<void>>[first, second]);

    expect(client.sent, <String>['categorisation-outcome:1', 'categorisation-outcome:2']);
    expect(await left(), isEmpty);
  });

  test('a record older than 7 days is dropped unsent', () async {
    await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': 1});

    await sender(now: () => DateTime.now().add(const Duration(days: 8))).flush();

    expect(client.sent, isEmpty);
    expect(await left(), isEmpty);
  });

  test('a record whose consent has gone is dropped unsent', () async {
    await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': 1});

    await sender(allowed: (_) async => false).flush();

    expect(client.sent, isEmpty);
    expect(await left(), isEmpty);
  });

  test('flushes on start, on a timer and on app resume', () async {
    await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': 1});
    final CategorisationTelemetrySender s = sender();
    addTearDown(s.dispose);

    s.startAutomaticFlushing(interval: const Duration(milliseconds: 300));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(client.sent, hasLength(1));

    await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': 2});
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(client.sent, hasLength(2));

    await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': 3});
    final TestWidgetsFlutterBinding binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(client.sent, hasLength(3));
  });

  test('an unexpected failure is reported and nothing throws', () async {
    await outbox.enqueue('categorisation-outcome', <String, dynamic>{'n': 1});
    client.answer = (_) => throw StateError('boom');

    await sender().flush();

    expect(errors, hasLength(1));
  });
}
