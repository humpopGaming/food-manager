import 'shopping_item.dart';

/// A named, independently switchable list of Items (spec 006 — Multi List
/// Functionality). Persisted nested inside `lists.json`'s `lists` array,
/// each carrying its own Items and its own Category display order.
class ShoppingList {
  ShoppingList({
    required this.id,
    required this.name,
    required this.displayOrder,
    required this.categoryOrder,
    required this.items,
    this.householdId,
    this.ownerDeviceId,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ShoppingList.fromJson(Map<String, dynamic> json) {
    return ShoppingList(
      id: json['id'] as String,
      name: json['name'] as String,
      displayOrder: (json['displayOrder'] as num).toInt(),
      categoryOrder: (json['categoryOrder'] as List<dynamic>? ?? <dynamic>[])
          .map((dynamic e) => e as String)
          .toList(),
      items: (json['items'] as List<dynamic>? ?? <dynamic>[])
          .map((dynamic e) => ShoppingItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      householdId: json['householdId'] as String?,
      ownerDeviceId: json['ownerDeviceId'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }

  final String id;
  String name;
  int displayOrder;
  List<String> categoryOrder;
  List<ShoppingItem> items;
  String? householdId;
  String? ownerDeviceId;
  final DateTime createdAt;
  DateTime updatedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'displayOrder': displayOrder,
        'categoryOrder': categoryOrder,
        'items': items.map((ShoppingItem i) => i.toJson()).toList(),
        'householdId': householdId,
        'ownerDeviceId': ownerDeviceId,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  /// Whether [deviceId] owns this list — true for any unshared list (no
  /// owner distinction to apply) or when this device is the one that shared
  /// it (FR-020). Drives every owner-gated decision: "Delete list"/"Share
  /// list" (FR-020/FR-035), "Manage categories" (FR-032), and the two
  /// distinct Lists Home badges (FR-024/FR-031).
  bool isOwnedByDevice(String deviceId) => ownerDeviceId == null || ownerDeviceId == deviceId;
}

/// Rejects empty/whitespace-only list names (FR-005). Returns the trimmed
/// name on success; throws [ArgumentError] otherwise.
String validateListName(String name) {
  final String trimmed = name.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError('List name must not be empty.');
  }
  return trimmed;
}
