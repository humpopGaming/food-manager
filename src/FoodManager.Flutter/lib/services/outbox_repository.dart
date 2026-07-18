import 'package:uuid/uuid.dart';

import '../models/outbox_record.dart';
import 'json_store.dart';

/// Generic ordered queue of pending outbound records, persisted immediately
/// on enqueue with no dependency on network availability. Not error-specific
/// — any feature (error reporting today, List Sharing later) can enqueue its
/// own record [type] through this same queue.
class OutboxRepository {
  OutboxRepository()
      : _store = JsonStore(
          fileName: 'outbox.json',
          seedAssetPath: 'assets/data/outbox.json',
        );

  /// Bounds on-device storage growth during sustained offline periods;
  /// beyond this, the oldest queued record is evicted first.
  static const int maxRecords = 200;

  static const Uuid _uuid = Uuid();

  final JsonStore _store;

  Future<OutboxRecord> enqueue(String type, Map<String, dynamic> payload) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<OutboxRecord> records = _recordsOf(doc);
      final OutboxRecord record = OutboxRecord(
        id: _uuid.v4(),
        type: type,
        payload: payload,
        capturedAt: DateTime.now().toUtc(),
      );
      records.add(record);
      while (records.length > maxRecords) {
        records.removeAt(0);
      }
      doc['records'] = records.map((OutboxRecord r) => r.toJson()).toList();
      return record;
    });
  }

  Future<List<OutboxRecord>> list() async {
    final Map<String, dynamic> doc = await _store.read();
    return _recordsOf(doc);
  }

  Future<void> ack(String id) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<OutboxRecord> records = _recordsOf(doc);
      records.removeWhere((OutboxRecord r) => r.id == id);
      doc['records'] = records.map((OutboxRecord r) => r.toJson()).toList();
    });
  }

  List<OutboxRecord> _recordsOf(Map<String, dynamic> doc) {
    final List<dynamic> raw = (doc['records'] as List<dynamic>?) ?? <dynamic>[];
    return raw.map((dynamic r) => OutboxRecord.fromJson(r as Map<String, dynamic>)).toList();
  }
}
