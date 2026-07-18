/// A pending record queued on-device awaiting delivery to the server's
/// generic events endpoint. Not error-specific — [type] is opaque, so other
/// features (e.g. List Sharing) can enqueue their own record types through
/// the same outbox.
class OutboxRecord {
  OutboxRecord({
    required this.id,
    required this.type,
    required this.payload,
    required this.capturedAt,
  });

  factory OutboxRecord.fromJson(Map<String, dynamic> json) {
    return OutboxRecord(
      id: json['id'] as String,
      type: json['type'] as String,
      payload: Map<String, dynamic>.from(json['payload'] as Map),
      capturedAt: DateTime.parse(json['capturedAt'] as String),
    );
  }

  final String id;
  final String type;
  final Map<String, dynamic> payload;
  final DateTime capturedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type,
        'payload': payload,
        'capturedAt': capturedAt.toUtc().toIso8601String(),
      };
}
