/// The id of the built-in "Uncategorized" category that orphaned items are
/// reassigned to when their category is deleted. Mirrors the constant used
/// throughout the original FoodManager.Mobile app.
const String kUncategorizedId = '00000000-0009-0009-0009-000000000000';

/// A shopping-list grouping such as "Dairy" or "Produce".
class Category {
  Category({
    required this.id,
    required this.name,
    required this.displayOrder,
    required this.isSystemDefault,
    required this.createdAt,
  });

  factory Category.fromJson(Map<String, dynamic> json) {
    return Category(
      id: json['id'] as String,
      name: json['name'] as String,
      displayOrder: (json['displayOrder'] as num).toInt(),
      isSystemDefault: json['isSystemDefault'] as bool? ?? false,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }

  final String id;
  String name;
  int displayOrder;
  final bool isSystemDefault;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'displayOrder': displayOrder,
        'isSystemDefault': isSystemDefault,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };
}
