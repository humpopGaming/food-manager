import 'categorisation_suggestion.dart';

/// Max length for a [ShoppingItem.name], enforced on the add bar and edit
/// sheet's name fields (bug #9, 2026-09-26 QA pass: an unbounded name — a
/// 90-char paste, or a keyboard swipe-typing mishap — overflows the row
/// layout and is almost never what the user meant to type).
const int kMaxItemNameLength = 80;

/// How a shopping item was created.
enum ItemSource { manual, voice }

ItemSource _itemSourceFromJson(String? value) {
  return ItemSource.values.firstWhere(
    (ItemSource source) => source.name.toLowerCase() == (value ?? 'manual').toLowerCase(),
    orElse: () => ItemSource.manual,
  );
}

/// A single row on the shopping list.
class ShoppingItem {
  ShoppingItem({
    required this.id,
    required this.name,
    required this.categoryId,
    this.quantity,
    this.unit,
    this.note,
    this.source = ItemSource.manual,
    this.isPurchased = false,
    this.isStruck = false,
    this.checkedAt,
    required this.createdAt,
    required this.updatedAt,
    this.suggestion,
  });

  factory ShoppingItem.fromJson(Map<String, dynamic> json) {
    return ShoppingItem(
      id: json['id'] as String,
      name: json['name'] as String,
      categoryId: json['categoryId'] as String,
      quantity: (json['quantity'] as num?)?.toDouble(),
      unit: json['unit'] as String?,
      note: json['note'] as String?,
      source: _itemSourceFromJson(json['source'] as String?),
      isPurchased: json['isPurchased'] as bool? ?? false,
      isStruck: json['isStruck'] as bool? ?? false,
      checkedAt: json['checkedAt'] == null ? null : DateTime.parse(json['checkedAt'] as String),
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      suggestion: CategorisationSuggestion.tryParse(json['suggestion']),
    );
  }

  final String id;
  String name;
  String categoryId;
  double? quantity;
  String? unit;
  String? note;
  ItemSource source;
  bool isPurchased;
  bool isStruck;
  DateTime? checkedAt;
  DateTime createdAt;
  DateTime updatedAt;

  /// What Categorisation suggested (spec 033). On this device only; owned by
  /// `CategorisationTelemetryService`.
  CategorisationSuggestion? suggestion;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'categoryId': categoryId,
        'quantity': quantity,
        'unit': unit,
        'note': note,
        'source': source == ItemSource.manual ? 'Manual' : 'Voice',
        'isPurchased': isPurchased,
        'isStruck': isStruck,
        'checkedAt': checkedAt?.toUtc().toIso8601String(),
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        if (suggestion != null) 'suggestion': suggestion!.toJson(),
      };

  ShoppingItem copyWith() => ShoppingItem.fromJson(toJson());
}
