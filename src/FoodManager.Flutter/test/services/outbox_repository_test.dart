import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/outbox_repository.dart';

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  test('enqueue writes a record immediately with no network call involved', () async {
    final OutboxRepository repo = OutboxRepository();

    final record = await repo.enqueue('client-error', <String, dynamic>{'message': 'boom'});

    final records = await repo.list();
    expect(records, hasLength(1));
    expect(records.single.id, record.id);
    expect(records.single.type, 'client-error');
    expect(records.single.payload['message'], 'boom');
  });

  test('records are read back in insertion order', () async {
    final OutboxRepository repo = OutboxRepository();

    await repo.enqueue('client-error', <String, dynamic>{'n': 1});
    await repo.enqueue('client-error', <String, dynamic>{'n': 2});
    await repo.enqueue('client-error', <String, dynamic>{'n': 3});

    final records = await repo.list();
    expect(records.map((r) => r.payload['n']).toList(), <int>[1, 2, 3]);
  });

  test('enqueueing beyond the cap evicts the oldest record first', () async {
    final OutboxRepository repo = OutboxRepository();

    for (int i = 0; i < OutboxRepository.maxRecords; i++) {
      await repo.enqueue('client-error', <String, dynamic>{'n': i});
    }
    // One more than the cap.
    await repo.enqueue('client-error', <String, dynamic>{'n': OutboxRepository.maxRecords});

    final records = await repo.list();
    expect(records, hasLength(OutboxRepository.maxRecords));
    // Oldest (n: 0) was evicted; the newest record is present.
    expect(records.first.payload['n'], 1);
    expect(records.last.payload['n'], OutboxRepository.maxRecords);
  });

  test('a non-error record type queues, lists, and acks the same as an error record', () async {
    final OutboxRepository repo = OutboxRepository();

    final record = await repo.enqueue(
      'list-sharing-sync-placeholder',
      <String, dynamic>{'note': 'a future record type this outbox has never seen before'},
    );

    final beforeAck = await repo.list();
    expect(beforeAck, hasLength(1));
    expect(beforeAck.single.type, 'list-sharing-sync-placeholder');

    await repo.ack(record.id);

    final afterAck = await repo.list();
    expect(afterAck, isEmpty);
  });

  test('ack removes a record so it is not resent', () async {
    final OutboxRepository repo = OutboxRepository();

    final a = await repo.enqueue('client-error', <String, dynamic>{'n': 1});
    await repo.enqueue('client-error', <String, dynamic>{'n': 2});

    await repo.ack(a.id);

    final records = await repo.list();
    expect(records, hasLength(1));
    expect(records.single.payload['n'], 2);
  });

  // Spec 033: categorisation telemetry shares the outbox but must never crowd anything else out.
  group('telemetry records', () {
    test('are capped at 50 across both types, oldest evicted first', () async {
      final OutboxRepository repo = OutboxRepository();
      await repo.enqueue('client-error', <String, dynamic>{'n': 'error'});
      for (int i = 0; i < 52; i++) {
        await repo.enqueue(
            i.isEven ? 'categorisation-outcome' : 'categorisation-shared-name', <String, dynamic>{'n': i});
      }

      final records = await repo.list();
      expect(records, hasLength(51));
      expect(records.first.type, 'client-error');
      expect(records[1].payload['n'], 2);
    });

    test('never evict error or household records, even when the outbox is full', () async {
      final OutboxRepository repo = OutboxRepository();
      await repo.enqueue('categorisation-outcome', <String, dynamic>{'n': 'old telemetry'});
      for (int i = 0; i < OutboxRepository.maxRecords - 1; i++) {
        await repo.enqueue(i.isEven ? 'client-error' : 'shopping-item-add', <String, dynamic>{'n': i});
      }

      await repo.enqueue('categorisation-outcome', <String, dynamic>{'n': 'new telemetry'});
      var records = await repo.list();
      expect(records, hasLength(OutboxRepository.maxRecords));
      expect(records.where((r) => r.type.startsWith('categorisation-')).single.payload['n'], 'new telemetry');

    });

    test('are dropped themselves when the outbox is full of other records', () async {
      final OutboxRepository repo = OutboxRepository();
      for (int i = 0; i < OutboxRepository.maxRecords; i++) {
        await repo.enqueue('client-error', <String, dynamic>{'n': i});
      }

      await repo.enqueue('categorisation-outcome', <String, dynamic>{'n': 'no room'});

      final records = await repo.list();
      expect(records, hasLength(OutboxRepository.maxRecords));
      expect(records.map((r) => r.type).toSet(), <String>{'client-error'});
      expect(records.first.payload['n'], 0);
    });

    test('removeWhereType drops only that type', () async {
      final OutboxRepository repo = OutboxRepository();
      await repo.enqueue('categorisation-shared-name', <String, dynamic>{});
      await repo.enqueue('categorisation-outcome', <String, dynamic>{});

      await repo.removeWhereType('categorisation-shared-name');

      expect((await repo.list()).single.type, 'categorisation-outcome');
    });
  });
}
