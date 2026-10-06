/// The id of the built-in "Uncategorized" category that orphaned items are
/// reassigned to when their category is deleted. Mirrors the constant used
/// throughout the original FoodManager.Mobile app.
const String kUncategorizedId = '00000000-0009-0009-0009-000000000000';

/// A shopping-list grouping such as "Dairy" or "Produce". Identity only —
/// display order is per-list now (`ShoppingList.categoryOrder`, spec 006),
/// not a flat property of the Category itself.
class Category {
  Category({
    required this.id,
    required this.name,
    required this.isSystemDefault,
    required this.createdAt,
    this.icon,
    this.color,
  });

  factory Category.fromJson(Map<String, dynamic> json) {
    return Category(
      id: json['id'] as String,
      name: json['name'] as String,
      isSystemDefault: json['isSystemDefault'] as bool? ?? false,
      createdAt: DateTime.parse(json['createdAt'] as String),
      icon: json['icon'] as String?,
      color: json['color'] as String?,
    );
  }

  final String id;
  String name;
  final bool isSystemDefault;
  final DateTime createdAt;

  /// User-chosen emoji (Customize Category Sheet, STITCH-HANDOVER.md §11/§12).
  /// Null falls back to the name-keyword-derived default (`categoryIconFor`).
  String? icon;

  /// User-chosen background swatch id (`fmCategorySwatches`), null falls
  /// back to display-only decorative defaults.
  ///
  /// A saved id that is no longer offered (the picker was cut to 6 swatches)
  /// is not an error: it renders as `fmDefaultCategorySwatch` via
  /// `fmCategorySwatchOrDefault`. The stored value is left untouched until
  /// the user opens Customize Category and saves, which seeds the sheet's
  /// selection from that default and so rewrites the id to
  /// `fmDefaultCategorySwatch`.
  String? color;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'isSystemDefault': isSystemDefault,
        'createdAt': createdAt.toUtc().toIso8601String(),
        if (icon != null) 'icon': icon,
        if (color != null) 'color': color,
      };
}
