import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/categorisation_suggestion.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/category_correction.dart';
import 'package:food_manager/services/ai_categorization_service.dart';
import 'package:food_manager/services/correction_service.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/seed_dictionary.dart';

/// 'milk' and the Dairy name point one way, Bakery another; anything else is at 0.3 to Dairy.
class _FakeEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => switch (text.toLowerCase()) {
        'dairy' || 'milk' => <double>[1, 0, 0],
        'bakery' => <double>[0, 1, 0],
        _ => <double>[0.3, 0, 0.954],
      };
}

class _EmptyEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

class _NoCorrections implements CorrectionService {
  @override
  Future<List<CategoryCorrection>> getAll() async => <CategoryCorrection>[];

  @override
  Future<void> record(CategoryCorrection correction) async {}
}

Category _category(String id, String name) =>
    Category(id: id, name: name, isSystemDefault: true, createdAt: DateTime.now().toUtc());

SeedDictionary _seeds() => SeedDictionary.fromParts(
      labels: <String>['dairy'],
      labelEmbeddings: <List<double>>[
        <double>[1, 0, 0]
      ],
      entries: <SeedEntry>[SeedEntry(name: 'Milk', label: 'dairy', embedding: Float32List.fromList(<double>[1, 0, 0]))],
    );

AiCategorizationService _service(Embedder embedder) => AiCategorizationService(
      embedder,
      correctionService: _NoCorrections(),
      seedDictionaryLoader: () async => _seeds(),
    );

/// Spec 033: what decided a suggestion. (`suggestCategory` itself is covered by
/// `test/ai_categorization_service_test.dart`.)
void main() {
  test('suggestWithDetails says what decided the suggestion', () async {
    final CategorisationResult r = await _service(_FakeEmbedder())
        .suggestWithDetails('  milk ', <Category>[_category('dairy', 'Dairy'), _category('bakery', 'Bakery')]);

    expect(r.categoryId, 'dairy');
    expect(r.similarity, closeTo(1, 1e-6));
    expect(r.source, SuggestionSource.seed);
    expect(r.nearestCategoryId, 'dairy');
    expect(r.margin, inInclusiveRange(0, 1));
    expect(r.exactSeedMatch, isTrue, reason: 'seed item "Milk", ignoring case and spaces');
    expect(r.modelSha, 'unknown');
    expect(r.seedSha, 'unknown');
  });

  test('not sure keeps the similarity and nearest Category it fell short of', () async {
    final CategorisationResult r =
        await _service(_FakeEmbedder()).suggestWithDetails('widget', <Category>[_category('dairy', 'Dairy')]);

    expect(r.categoryId, kUncategorizedId);
    expect(r.nearestCategoryId, 'dairy');
    expect(r.similarity, closeTo(0.3, 1e-3));
    expect(r.exactSeedMatch, isFalse);
  });

  test('with no embedder the source is none', () async {
    final CategorisationResult r =
        await _service(_EmptyEmbedder()).suggestWithDetails('milk', <Category>[_category('dairy', 'Dairy')]);

    expect(r.categoryId, kUncategorizedId);
    expect(r.source, SuggestionSource.none);
    expect(r.similarity, 0);
    expect(r.nearestCategoryId, isNull);
  });
}
