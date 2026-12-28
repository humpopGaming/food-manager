import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/outbox_record.dart';
import 'package:food_manager/services/error_reporting_service.dart';
import 'package:food_manager/services/events_client.dart';
import 'package:food_manager/services/outbox_repository.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

class FakeEventsClient extends EventsClient {
  FakeEventsClient({this.deliverIds = const <String>{}}) : super(baseUrl: 'http://unused');

  /// If empty, every send succeeds. Otherwise only sends whose payload
  /// carries an `id` present in this set succeed.
  final Set<String> deliverIds;
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];

  @override
  Future<bool> send(String type, Map<String, dynamic> payload) async {
    sent.add(<String, dynamic>{'type': type, 'payload': payload});
    if (deliverIds.isEmpty) return true;
    return deliverIds.contains(payload['marker']);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
      appName: 'FoodManager',
      packageName: 'com.example.food_manager',
      version: '0.1.001',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  test('capturing an error enqueues it immediately, independent of network availability', () async {
    final OutboxRepository outbox = OutboxRepository();
    // Never delivers, so the enqueued record's presence can't depend on the
    // timing/outcome of the best-effort flush captureError also triggers.
    final FakeEventsClient client = FakeEventsClient(deliverIds: <String>{'never-matches'});
    final ErrorReportingService service = ErrorReportingService(outboxRepository: outbox, eventsClient: client);

    await service.captureError(Exception('boom'), StackTrace.current, screen: 'ShoppingListPage');

    final records = await outbox.list();
    expect(records, hasLength(1));
    expect(records.single.type, 'client-error');
    expect(records.single.payload['message'], contains('boom'));
    expect(records.single.payload['screen'], 'ShoppingListPage');
  });

  test("a parse error never carries the text it failed to parse (spec 033: Item names)", () async {
    final OutboxRepository outbox = OutboxRepository();
    final ErrorReportingService service = ErrorReportingService(
        outboxRepository: outbox, eventsClient: FakeEventsClient(deliverIds: <String>{'never-matches'}));
    Object? error;
    try {
      // A corrupt lists.json.
      jsonDecode('{"lists": [{"name": "Grandma\'s pills", ');
    } on FormatException catch (e) {
      error = e;
    }
    expect(error.toString(), contains('pills'), reason: 'Dart quotes the source: that is the leak');

    await service.captureError(error!, StackTrace.current, handled: true, context: 'categorization.telemetry');

    final Map<String, dynamic> payload = (await outbox.list()).single.payload;
    expect(payload.toString(), isNot(contains('pills')));
    expect(payload['message'], startsWith('FormatException: Unexpected'));
  });

  test('capturing an error also attempts an immediate best-effort flush', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient client = FakeEventsClient();
    final ErrorReportingService service = ErrorReportingService(outboxRepository: outbox, eventsClient: client);

    await service.captureError(Exception('boom'), StackTrace.current, screen: 'ShoppingListPage');
    // Real (temp-dir) file I/O underlies the outbox, so give the unawaited
    // flush a real slice of wall-clock time rather than counting ticks.
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(client.sent, hasLength(1));
    expect(client.sent.single['payload']['message'], contains('boom'));
    expect(await outbox.list(), isEmpty); // delivered and acked already
  });

  test('capture succeeds even when the immediate flush attempt fails', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient neverDelivers = FakeEventsClient(deliverIds: <String>{'never-matches'});
    final ErrorReportingService service =
        ErrorReportingService(outboxRepository: outbox, eventsClient: neverDelivers);

    await service.captureError(Exception('boom'), StackTrace.current, screen: 'ShoppingListPage');
    // Real (temp-dir) file I/O underlies the outbox, so give the unawaited
    // flush a real slice of wall-clock time rather than counting ticks.
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final records = await outbox.list();
    expect(records, hasLength(1)); // still queued, retried on the next trigger
  });

  test('flush sends all queued records through EventsClient in order', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient client = FakeEventsClient();
    final ErrorReportingService service = ErrorReportingService(outboxRepository: outbox, eventsClient: client);

    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'first'});
    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'second'});

    await service.flush();

    expect(client.sent.map((s) => s['payload']['marker']).toList(), <String>['first', 'second']);
  });

  test('only confirmed-delivered records are removed from the outbox', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient client = FakeEventsClient(deliverIds: <String>{'delivered'});
    final ErrorReportingService service = ErrorReportingService(outboxRepository: outbox, eventsClient: client);

    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'delivered'});
    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'undelivered'});

    await service.flush();

    final remaining = await outbox.list();
    expect(remaining, hasLength(1));
    expect(remaining.single.payload['marker'], 'undelivered');
  });

  test('a failed flush leaves the record queued for the next trigger', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient neverDelivers = FakeEventsClient(deliverIds: <String>{'unreachable-marker'});
    final ErrorReportingService service =
        ErrorReportingService(outboxRepository: outbox, eventsClient: neverDelivers);

    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'still-pending'});
    await service.flush();

    final afterFirstFlush = await outbox.list();
    expect(afterFirstFlush, hasLength(1));

    await service.flush();
    final afterSecondFlush = await outbox.list();
    expect(afterSecondFlush, hasLength(1));
    expect(afterSecondFlush.single.payload['marker'], 'still-pending');
  });

  test('flush leaves non-error outbox records (household sync) untouched and unsent', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient client = FakeEventsClient();
    final ErrorReportingService service = ErrorReportingService(outboxRepository: outbox, eventsClient: client);

    await outbox.enqueue('household-item-add', <String, dynamic>{'marker': 'sync'});
    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'err'});

    await service.flush();

    expect(client.sent.map((s) => s['type']).toList(), <String>['client-error']);
    final remaining = await outbox.list();
    expect(remaining.map((r) => r.type).toList(), <String>['household-item-add']);
  });

  test('flush stops at the first undelivered record instead of retrying the rest while offline', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient client = FakeEventsClient(deliverIds: <String>{'never-matches'});
    final ErrorReportingService service = ErrorReportingService(outboxRepository: outbox, eventsClient: client);

    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'a'});
    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'b'});
    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'c'});

    await service.flush();

    expect(client.sent, hasLength(1));
  });

  test('overlapping flushes send each record only once', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient client = FakeEventsClient();
    final ErrorReportingService service = ErrorReportingService(outboxRepository: outbox, eventsClient: client);

    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'only'});

    await Future.wait(<Future<void>>[service.flush(), service.flush(), service.flush()]);

    expect(client.sent, hasLength(1));
  });

  test('records older than a week are discarded rather than retried forever', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient client = FakeEventsClient(deliverIds: <String>{'never-matches'});
    final ErrorReportingService service = ErrorReportingService(
      outboxRepository: outbox,
      eventsClient: client,
      now: () => DateTime.now().toUtc().add(const Duration(days: 8)),
    );

    await outbox.enqueue('client-error', <String, dynamic>{'marker': 'stale'});
    await service.flush();

    expect(client.sent, isEmpty);
    expect(await outbox.list(), isEmpty);
  });

  test('nothing is captured or queued while the analytics/diagnostics consent is off', () async {
    final OutboxRepository outbox = OutboxRepository();
    final FakeEventsClient client = FakeEventsClient();
    final ErrorReportingService service = ErrorReportingService(
      outboxRepository: outbox,
      eventsClient: client,
      isEnabled: () async => false,
    );

    await service.captureError(Exception('boom'), StackTrace.current, screen: 'x');

    expect(await outbox.list(), isEmpty);
  });

  test('captureError never throws even if the outbox is unusable', () async {
    final ErrorReportingService service = ErrorReportingService(
      outboxRepository: ThrowingOutbox(),
      eventsClient: FakeEventsClient(),
    );

    await expectLater(service.captureError(Exception('boom'), StackTrace.current), completes);
  });

  test('a handled error is recorded with handled=true and its context', () async {
    final OutboxRepository outbox = OutboxRepository();
    final ErrorReportingService service = ErrorReportingService(
      outboxRepository: outbox,
      eventsClient: FakeEventsClient(deliverIds: <String>{'never-matches'}),
    );

    await service.captureError(Exception('nope'), StackTrace.current, handled: true, context: 'household_sync.fetch');

    final payload = (await outbox.list()).single.payload;
    expect(payload['handled'], isTrue);
    expect(payload['context'], 'household_sync.fetch');
  });

  test('the same error repeating in a burst is recorded once', () async {
    final OutboxRepository outbox = OutboxRepository();
    final ErrorReportingService service = ErrorReportingService(
      outboxRepository: outbox,
      eventsClient: FakeEventsClient(deliverIds: <String>{'never-matches'}),
    );

    for (int i = 0; i < 20; i++) {
      await service.captureError(Exception('loop'), StackTrace.current, screen: 'x');
    }

    expect(await outbox.list(), hasLength(1));
  });

  test('user-identifying and secret content is redacted and payload size is capped', () async {
    final OutboxRepository outbox = OutboxRepository();
    final ErrorReportingService service = ErrorReportingService(
      outboxRepository: outbox,
      eventsClient: FakeEventsClient(deliverIds: <String>{'never-matches'}),
    );
    final String jwt = 'eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiIxMjMifQ.c2lnbmF0dXJl';

    await service.captureError(
      Exception('failed for alice@example.com Authorization: Bearer abc123 token $jwt '
          'GET https://host/x?deviceId=secret123&y=1 ${'z' * 5000}'),
      StackTrace.fromString('a' * 20000),
    );

    final payload = (await outbox.list()).single.payload;
    final String message = payload['message'] as String;
    expect(message, isNot(contains('alice@example.com')));
    expect(message, isNot(contains('abc123')));
    expect(message, isNot(contains(jwt)));
    expect(message, isNot(contains('secret123')));
    expect(message.length, lessThanOrEqualTo(1000));
    expect((payload['stackTrace'] as String).length, lessThanOrEqualTo(8000));
  });
}

class ThrowingOutbox extends OutboxRepository {
  @override
  Future<OutboxRecord> enqueue(String type, Map<String, dynamic> payload) => throw StateError('disk full');
}
