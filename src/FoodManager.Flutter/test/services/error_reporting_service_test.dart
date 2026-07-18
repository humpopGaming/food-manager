import 'package:flutter_test/flutter_test.dart';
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
    final FakeEventsClient client = FakeEventsClient();
    final ErrorReportingService service = ErrorReportingService(outboxRepository: outbox, eventsClient: client);

    await service.captureError(Exception('boom'), StackTrace.current, screen: 'ShoppingListPage');

    final records = await outbox.list();
    expect(records, hasLength(1));
    expect(records.single.type, 'client-error');
    expect(records.single.payload['message'], contains('boom'));
    expect(records.single.payload['screen'], 'ShoppingListPage');
    expect(client.sent, isEmpty); // capture never touches the network directly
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
}
