/// A record of a manual drag-and-drop recategorization, logged so a future
/// model could learn from user corrections. Mirrors `SqliteCorrectionService`
/// from the original app, minus the SQLite storage.
class CategoryCorrection {
  CategoryCorrection({
    required this.itemName,
    required this.originalCategoryId,
    required this.correctedCategoryId,
    required this.timestamp,
    this.embedding,
  });

  factory CategoryCorrection.fromJson(Map<String, dynamic> json) {
    final dynamic rawEmbedding = json['embedding'];
    return CategoryCorrection(
      itemName: json['itemName'] as String,
      originalCategoryId: json['originalCategoryId'] as String,
      correctedCategoryId: json['correctedCategoryId'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
      embedding: rawEmbedding == null
          ? null
          : (rawEmbedding as List<dynamic>).map((dynamic e) => (e as num).toDouble()).toList(),
    );
  }

  final String itemName;
  final String originalCategoryId;
  final String correctedCategoryId;
  final DateTime timestamp;

  /// L2-normalized 384-dim vector of [itemName], computed at correction
  /// time. Nullable: a correction is always persisted even if embedding
  /// fails (model unavailable) — see `CorrectionService.record`.
  final List<double>? embedding;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'itemName': itemName,
        'originalCategoryId': originalCategoryId,
        'correctedCategoryId': correctedCategoryId,
        'timestamp': timestamp.toUtc().toIso8601String(),
        if (embedding != null) 'embedding': embedding,
      };
}
