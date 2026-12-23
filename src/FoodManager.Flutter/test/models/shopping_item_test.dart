import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/categorisation_suggestion.dart';
import 'package:food_manager/models/shopping_item.dart';

Map<String, dynamic> _json() => <String, dynamic>{
      'id': 'i1',
      'name': 'Milk',
      'categoryId': 'c1',
      'createdAt': '2026-01-01T00:00:00.000Z',
      'updatedAt': '2026-01-01T00:00:00.000Z',
    };

void main() {
  test('an Item saved before spec 033 loads with no suggestion and writes none', () {
    final ShoppingItem item = ShoppingItem.fromJson(_json());
    expect(item.suggestion, isNull);
    expect(item.toJson().containsKey('suggestion'), isFalse);
  });

  test('the suggestion round-trips, including through copyWith', () {
    final ShoppingItem item = ShoppingItem.fromJson(_json())
      ..suggestion = CategorisationSuggestion(
        categoryId: 'c1',
        categoryKey: 'custom',
        similarity: 0.6,
        margin: 0,
        source: SuggestionSource.seed,
        exactSeedMatch: true,
        modelSha: 'm',
        seedSha: 's',
        addPath: AddPath.typed,
        addedAt: DateTime.utc(2026),
        state: SuggestionState.notSure,
      );
    expect(item.copyWith().suggestion!.toJson(), item.suggestion!.toJson());
  });
}
