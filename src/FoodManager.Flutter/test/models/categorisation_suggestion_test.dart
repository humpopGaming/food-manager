import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/categorisation_suggestion.dart';

CategorisationSuggestion _suggestion() => CategorisationSuggestion(
      categoryId: 'id-dairy',
      categoryKey: 'dairy',
      nearestKey: 'dairy',
      similarity: 0.8123,
      margin: 0.25,
      source: SuggestionSource.categoryName,
      exactSeedMatch: false,
      modelSha: '0a1b2c3d4e5f',
      seedSha: 'abcdef012345',
      addPath: AddPath.voiceSync,
      addedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
      state: SuggestionState.pending,
    );

void main() {
  test('round-trips through JSON', () {
    final Map<String, dynamic> json = _suggestion().toJson();
    expect(json['source'], 'category_name');
    expect(json['addPath'], 'voice_sync');
    expect(CategorisationSuggestion.tryParse(json)!.toJson(), json);
  });

  test('an unknown state is tolerated and stays inert', () {
    final Map<String, dynamic> json = _suggestion().toJson()..['state'] = 'something_newer';
    expect(CategorisationSuggestion.tryParse(json)!.state, SuggestionState.unknown);
  });

  test('a malformed value reads as no suggestion rather than breaking the list', () {
    expect(CategorisationSuggestion.tryParse(null), isNull);
    expect(CategorisationSuggestion.tryParse('nonsense'), isNull);
    expect(CategorisationSuggestion.tryParse(<String, dynamic>{'categoryId': 3}), isNull);
  });
}
