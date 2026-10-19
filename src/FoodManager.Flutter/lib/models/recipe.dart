import 'recipe_scaling.dart';

/// One ingredient line: an optional amount and unit, then the name ("500 g chicken thighs", "salt").
class RecipeIngredient {
  const RecipeIngredient({this.quantity, this.unit, required this.name});

  final double? quantity;
  final String? unit;
  final String name;

  factory RecipeIngredient.fromJson(Map<String, Object?> json) => RecipeIngredient(
        quantity: (json['quantity'] as num?)?.toDouble(),
        unit: json['unit'] as String?,
        name: (json['name'] as String?) ?? '',
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (quantity != null) 'quantity': quantity,
        if (unit != null) 'unit': unit,
        'name': name,
      };

  /// True when scaling changes what is shown, so the UI can mark the amount as scaled.
  bool isScaled({required int fromServings, required int toServings}) => quantity != null && fromServings != toServings;

  /// The line as shown for [toServings] when the recipe was written for [fromServings].
  String text({required int fromServings, required int toServings}) {
    final String amount = amountText(fromServings: fromServings, toServings: toServings);
    return amount.isEmpty ? name : '$amount $name';
  }

  /// Just the amount and unit ("1½ cups"), empty when the line has neither. A unit with no amount
  /// ("pinch") is shown as written.
  String amountText({required int fromServings, required int toServings}) {
    final double? q = quantity;
    final String? u = unit;
    if (q == null) return u ?? '';
    final ({String number, String unit}) a = formatAmount(q * toServings / fromServings, u);
    return a.unit.isEmpty ? a.number : '${a.number} ${a.unit}';
  }
}

/// A recipe. Indexed recipes carry facts plus a link only (title, ingredients, times, servings,
/// source, URL, tags); [method] is free text and exists only on the user's own recipes, never on
/// one taken from another site.
class Recipe {
  const Recipe({
    required this.id,
    required this.title,
    this.imageUrl,
    this.prepMinutes,
    this.cookMinutes,
    required this.servings,
    required this.ingredients,
    this.tags = const <String>[],
    this.sourceName,
    this.sourceUrl,
    this.method,
    this.notes,
  });

  final String id;
  final String title;
  final String? imageUrl;
  final int? prepMinutes;
  final int? cookMinutes;
  final int servings;
  final List<RecipeIngredient> ingredients;
  final List<String> tags;
  final String? sourceName;
  final String? sourceUrl;
  final String? method;
  final String? notes;

  /// Prep plus cook time, or null when neither is known.
  int? get totalMinutes => prepMinutes == null && cookMinutes == null ? null : (prepMinutes ?? 0) + (cookMinutes ?? 0);

  factory Recipe.fromJson(Map<String, Object?> json) {
    final int servings = (json['servings'] as num?)?.toInt() ?? 1;
    return Recipe(
      id: json['id'] as String,
      title: (json['title'] as String?) ?? '',
      imageUrl: json['imageUrl'] as String?,
      prepMinutes: (json['prepMinutes'] as num?)?.toInt(),
      cookMinutes: (json['cookMinutes'] as num?)?.toInt(),
      servings: servings < 1 ? 1 : servings,
      ingredients: ((json['ingredients'] as List<Object?>?) ?? const <Object?>[])
          .map((Object? e) => RecipeIngredient.fromJson((e as Map<Object?, Object?>).cast<String, Object?>()))
          .toList(),
      tags: ((json['tags'] as List<Object?>?) ?? const <Object?>[]).whereType<String>().toList(),
      sourceName: json['sourceName'] as String?,
      sourceUrl: json['sourceUrl'] as String?,
      method: json['method'] as String?,
      notes: json['notes'] as String?,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'title': title,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (prepMinutes != null) 'prepMinutes': prepMinutes,
        if (cookMinutes != null) 'cookMinutes': cookMinutes,
        'servings': servings,
        'ingredients': ingredients.map((RecipeIngredient i) => i.toJson()).toList(),
        'tags': tags,
        if (sourceName != null) 'sourceName': sourceName,
        if (sourceUrl != null) 'sourceUrl': sourceUrl,
        if (method != null) 'method': method,
        if (notes != null) 'notes': notes,
      };
}
