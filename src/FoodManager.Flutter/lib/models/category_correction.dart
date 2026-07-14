/// A record of a manual drag-and-drop recategorization, logged so a future
/// model could learn from user corrections. Mirrors `SqliteCorrectionService`
/// from the original app, minus the SQLite storage.
class CategoryCorrection {
  CategoryCorrection({
    required this.itemName,
    required this.originalCategoryId,
    required this.correctedCategoryId,
    required this.timestamp,
  });

  factory CategoryCorrection.fromJson(Map<String, dynamic> json) {
    return CategoryCorrection(
      itemName: json['itemName'] as String,
      originalCategoryId: json['originalCategoryId'] as String,
      correctedCategoryId: json['correctedCategoryId'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
    );
  }

  final String itemName;
  final String originalCategoryId;
  final String correctedCategoryId;
  final DateTime timestamp;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'itemName': itemName,
        'originalCategoryId': originalCategoryId,
        'correctedCategoryId': correctedCategoryId,
        'timestamp': timestamp.toUtc().toIso8601String(),
      };
}
