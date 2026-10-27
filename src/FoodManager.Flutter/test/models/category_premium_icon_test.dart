import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/category.dart';

void main() {
  // P2: Premium icons are plain emoji and Premium colours plain swatch ids, so the stored and
  // synced format is unchanged and an old client still reads it (it falls back to the default
  // swatch for an id it doesn't know).
  test('a category with a Premium icon and colour round-trips through JSON unchanged', () {
    final Category original = Category(
      id: 'c1',
      name: 'Fruit',
      isSystemDefault: false,
      createdAt: DateTime.utc(2026, 10, 9),
      icon: '🍇',
      color: fmPremiumCategorySwatches.first.id,
    );

    final Category copy = Category.fromJson(jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>);

    expect(copy.icon, '🍇');
    expect(copy.color, fmPremiumCategorySwatches.first.id);
    expect(fmCategorySwatchOrDefault(copy.color).id, fmPremiumCategorySwatches.first.id);
  });

  test('an old emoji icon and an unknown colour id still load and display', () {
    final Category old = Category.fromJson(<String, dynamic>{
      'id': 'c2',
      'name': 'Pantry',
      'isSystemDefault': false,
      'createdAt': '2026-01-01T00:00:00.000Z',
      'icon': '🥫',
      'color': 'sunny-lemon',
    });

    expect(old.icon, '🥫');
    expect(fmCategorySwatchOrDefault(old.color), same(fmDefaultCategorySwatch));
  });
}
