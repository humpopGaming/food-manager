import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/category_correction.dart';
import 'package:food_manager/services/ai_categorization_service.dart';
import 'package:food_manager/services/correction_service.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/seed_dictionary.dart';

/// Returns a fixed embedding per input string so the categorizer's
/// thresholding/cosine-similarity logic can be tested without a real ONNX
/// model.
class FakeEmbedder implements Embedder {
  FakeEmbedder(this._vectors);

  final Map<String, List<double>> _vectors;

  @override
  Future<List<double>> embed(String text) async => _vectors[text] ?? <double>[0, 0, 0];
}

/// A `CorrectionService` stand-in that never touches disk and returns a
/// fixed, pre-embedded correction list.
class FakeCorrectionService implements CorrectionService {
  FakeCorrectionService([this._corrections = const <CategoryCorrection>[]]);

  final List<CategoryCorrection> _corrections;

  @override
  Future<List<CategoryCorrection>> getAll() async => _corrections;

  @override
  Future<void> record(CategoryCorrection correction) async {}
}

void main() {
  final Category dairy = Category(
    id: 'dairy',
    name: 'Dairy',
    isSystemDefault: true,
    createdAt: DateTime.now().toUtc(),
  );
  final Category uncategorized = Category(
    id: kUncategorizedId,
    name: 'Uncategorized',
    isSystemDefault: true,
    createdAt: DateTime.now().toUtc(),
  );

  AiCategorizationService buildService(Map<String, List<double>> vectors) {
    return AiCategorizationService(
      FakeEmbedder(vectors),
      correctionService: FakeCorrectionService(),
      seedDictionaryLoader: () async => SeedDictionary.empty(),
    );
  }

  group('category-name-only behaviour (pool reduces to today\'s comparisons)', () {
    test('suggests the closest category above the confidence threshold', () async {
      final AiCategorizationService service = buildService(<String, List<double>>{
        'Dairy': <double>[1, 0, 0],
        'Milk': <double>[0.9, 0.1, 0],
      });

      final String result = await service.suggestCategory('Milk', <Category>[dairy, uncategorized]);

      expect(result, 'dairy');
    });

    test('falls back to Uncategorized when no category clears the threshold', () async {
      final AiCategorizationService service = buildService(<String, List<double>>{
        'Dairy': <double>[1, 0, 0],
        'Wrench': <double>[0, 1, 0],
      });

      final String result = await service.suggestCategory('Wrench', <Category>[dairy, uncategorized]);

      expect(result, kUncategorizedId);
    });

    test('blank item name short-circuits to Uncategorized', () async {
      final AiCategorizationService service = buildService(<String, List<double>>{});

      final String result = await service.suggestCategory('   ', <Category>[dairy, uncategorized]);

      expect(result, kUncategorizedId);
    });

    test('renaming a category invalidates the cached name embedding', () async {
      // "Dairy" and "Cold Storage" point at very different vectors; the
      // service must re-embed after a rename rather than serve the stale
      // id-keyed cache (the bug research.md §3 calls out).
      final AiCategorizationService service = buildService(<String, List<double>>{
        'Dairy': <double>[1, 0, 0],
        'Cold Storage': <double>[0, 1, 0],
        'Milk': <double>[1, 0, 0], // matches "Dairy" only
      });

      final String firstResult = await service.suggestCategory('Milk', <Category>[dairy, uncategorized]);
      expect(firstResult, 'dairy');

      final Category renamed = Category(
        id: 'dairy',
        name: 'Cold Storage',
        isSystemDefault: true,
        createdAt: dairy.createdAt,
      );
      final String afterRename = await service.suggestCategory('Milk', <Category>[renamed, uncategorized]);
      // After rename, "dairy"'s cached vector should now be "Cold Storage"'s
      // vector ([0,1,0]), which no longer matches "Milk" ([1,0,0]) -> falls
      // back to Uncategorized rather than incorrectly reusing the stale cache.
      expect(afterRename, kUncategorizedId);
    });
  });

  group('seed dictionary integration (User Story 1)', () {
    SeedDictionary buildSeedDictionary({
      required List<String> labels,
      required List<List<double>> labelEmbeddings,
      required List<SeedEntry> entries,
    }) {
      return SeedDictionary.fromParts(labels: labels, labelEmbeddings: labelEmbeddings, entries: entries);
    }

    test('a label resolves to the single best category, only if cosine >= 0.35', () async {
      final SeedDictionary seed = buildSeedDictionary(
        labels: <String>['dairy'],
        labelEmbeddings: <List<double>>[
          <double>[1, 0, 0],
        ],
        entries: <SeedEntry>[
          SeedEntry(name: 'cheddar', label: 'dairy', embedding: Float32List.fromList(<double>[1, 0, 0])),
        ],
      );

      final AiCategorizationService service = AiCategorizationService(
        FakeEmbedder(<String, List<double>>{
          'Dairy': <double>[1, 0, 0], // cosine(dairy label, Dairy name) = 1.0 >= 0.35
          'Cheese': <double>[1, 0, 0],
        }),
        correctionService: FakeCorrectionService(),
        seedDictionaryLoader: () async => seed,
      );

      final String result = await service.suggestCategory('Cheese', <Category>[dairy, uncategorized]);
      expect(result, 'dairy');
    });

    test('a label below 0.35 for every category contributes nothing', () async {
      final SeedDictionary seed = buildSeedDictionary(
        labels: <String>['unrelated'],
        labelEmbeddings: <List<double>>[
          <double>[0, 1, 0], // orthogonal to Dairy's name embedding below
        ],
        entries: <SeedEntry>[
          SeedEntry(name: 'widget', label: 'unrelated', embedding: Float32List.fromList(<double>[0, 1, 0])),
        ],
      );

      final AiCategorizationService service = AiCategorizationService(
        FakeEmbedder(<String, List<double>>{
          'Dairy': <double>[1, 0, 0],
          'Widget': <double>[0, 1, 0],
        }),
        correctionService: FakeCorrectionService(),
        seedDictionaryLoader: () async => seed,
      );

      // "Widget" matches the seed item vector exactly, but the label never
      // resolved to any category (0.0 cosine against Dairy) — so it must not
      // land in Dairy via the seed pathway, and Dairy's own name is also
      // orthogonal to "Widget" -> Uncategorized.
      final String result = await service.suggestCategory('Widget', <Category>[dairy, uncategorized]);
      expect(result, kUncategorizedId);
    });

    test('a category matching no label gets no seed boost, scored on its name alone', () async {
      // "Party Supplies" category exists but no seed label resolves to it;
      // an unrelated item must not be force-matched there (spec Acceptance
      // Scenario 1.2).
      final Category partySupplies = Category(
        id: 'party',
        name: 'Party Supplies',
        isSystemDefault: false,
        createdAt: DateTime.now().toUtc(),
      );
      final SeedDictionary seed = buildSeedDictionary(
        labels: <String>['dairy'],
        labelEmbeddings: <List<double>>[
          <double>[1, 0, 0],
        ],
        entries: <SeedEntry>[
          SeedEntry(name: 'cheddar', label: 'dairy', embedding: Float32List.fromList(<double>[1, 0, 0])),
        ],
      );

      final AiCategorizationService service = AiCategorizationService(
        FakeEmbedder(<String, List<double>>{
          'Dairy': <double>[1, 0, 0],
          'Party Supplies': <double>[0, 1, 0],
          'Confetti': <double>[0, 0.9, 0.1],
        }),
        correctionService: FakeCorrectionService(),
        seedDictionaryLoader: () async => seed,
      );

      final String result = await service.suggestCategory('Confetti', <Category>[dairy, partySupplies, uncategorized]);
      expect(result, 'party');
    });

    test('the label->category map is computed once and reused, recomputed only when the category set changes', () async {
      int loadCount = 0;
      final SeedDictionary seed = buildSeedDictionary(
        labels: <String>['dairy'],
        labelEmbeddings: <List<double>>[
          <double>[1, 0, 0],
        ],
        entries: <SeedEntry>[
          SeedEntry(name: 'cheddar', label: 'dairy', embedding: Float32List.fromList(<double>[1, 0, 0])),
        ],
      );

      final AiCategorizationService service = AiCategorizationService(
        FakeEmbedder(<String, List<double>>{
          'Dairy': <double>[1, 0, 0],
          'a': <double>[1, 0, 0],
          'b': <double>[1, 0, 0],
        }),
        correctionService: FakeCorrectionService(),
        seedDictionaryLoader: () async {
          loadCount++;
          return seed;
        },
      );

      await service.suggestCategory('a', <Category>[dairy, uncategorized]);
      await service.suggestCategory('b', <Category>[dairy, uncategorized]);
      expect(loadCount, 1); // loaded once, reused across calls with the same category set
    });
  });

  group('correction integration (User Story 2)', () {
    test('a correction neighbour (1.0) beats an equally-similar seed (0.7) and name (0.5)', () async {
      final Category fridge = Category(
        id: 'fridge',
        name: 'Fridge',
        isSystemDefault: false,
        createdAt: DateTime.now().toUtc(),
      );
      final SeedDictionary seed = SeedDictionary.fromParts(
        labels: <String>['dairy'],
        labelEmbeddings: <List<double>>[
          <double>[0.9, 0.1, 0], // resolves to 'dairy' category
        ],
        entries: <SeedEntry>[
          SeedEntry(name: 'oat milk seed', label: 'dairy', embedding: Float32List.fromList(<double>[1, 0, 0])),
        ],
      );
      final CategoryCorrection correction = CategoryCorrection(
        itemName: 'oat milk',
        originalCategoryId: 'dairy',
        correctedCategoryId: 'fridge',
        timestamp: DateTime.now().toUtc(),
        embedding: <double>[1, 0, 0],
      );

      final AiCategorizationService service = AiCategorizationService(
        FakeEmbedder(<String, List<double>>{
          'Dairy': <double>[0.9, 0.1, 0],
          'Fridge': <double>[0.9, 0.1, 0], // equally similar name-wise
          'oat milk': <double>[1, 0, 0],
        }),
        correctionService: FakeCorrectionService(<CategoryCorrection>[correction]),
        seedDictionaryLoader: () async => seed,
      );

      final String result = await service.suggestCategory('oat milk', <Category>[dairy, fridge, uncategorized]);
      expect(result, 'fridge');
    });

    test('exact item-name re-add after a correction is suggested into the corrected category deterministically', () async {
      final Category fridge = Category(
        id: 'fridge',
        name: 'Fridge',
        isSystemDefault: false,
        createdAt: DateTime.now().toUtc(),
      );
      final CategoryCorrection correction = CategoryCorrection(
        itemName: 'oat milk',
        originalCategoryId: 'dairy',
        correctedCategoryId: 'fridge',
        timestamp: DateTime.now().toUtc(),
        embedding: <double>[1, 0, 0],
      );

      final AiCategorizationService service = AiCategorizationService(
        FakeEmbedder(<String, List<double>>{
          'Dairy': <double>[1, 0, 0],
          'Fridge': <double>[1, 0, 0],
          'oat milk': <double>[1, 0, 0],
        }),
        correctionService: FakeCorrectionService(<CategoryCorrection>[correction]),
        seedDictionaryLoader: () async => SeedDictionary.empty(),
      );

      for (int i = 0; i < 10; i++) {
        final String result = await service.suggestCategory('oat milk', <Category>[dairy, fridge, uncategorized]);
        expect(result, 'fridge');
      }
    });

    test('a correction whose correctedCategoryId is absent from the passed-in categories is excluded', () async {
      final CategoryCorrection orphaned = CategoryCorrection(
        itemName: 'oat milk',
        originalCategoryId: 'dairy',
        correctedCategoryId: 'deleted-category',
        timestamp: DateTime.now().toUtc(),
        embedding: <double>[0, 1, 0], // would otherwise dominate
      );

      final AiCategorizationService service = AiCategorizationService(
        FakeEmbedder(<String, List<double>>{
          'Dairy': <double>[1, 0, 0],
          'oat milk': <double>[1, 0, 0],
        }),
        correctionService: FakeCorrectionService(<CategoryCorrection>[orphaned]),
        seedDictionaryLoader: () async => SeedDictionary.empty(),
      );

      final String result = await service.suggestCategory('oat milk', <Category>[dairy, uncategorized]);
      expect(result, 'dairy'); // falls through to the name-only floor, not Uncategorized
    });

    test('a correction with a null or wrong-length embedding is skipped without throwing', () async {
      final CategoryCorrection noEmbedding = CategoryCorrection(
        itemName: 'oat milk',
        originalCategoryId: 'dairy',
        correctedCategoryId: 'dairy',
        timestamp: DateTime.now().toUtc(),
      );

      final AiCategorizationService service = AiCategorizationService(
        FakeEmbedder(<String, List<double>>{
          'Dairy': <double>[1, 0, 0],
          'oat milk': <double>[1, 0, 0],
        }),
        correctionService: FakeCorrectionService(<CategoryCorrection>[noEmbedding]),
        seedDictionaryLoader: () async => SeedDictionary.empty(),
      );

      expect(
        () async => service.suggestCategory('oat milk', <Category>[dairy, uncategorized]),
        returnsNormally,
      );
      final String result = await service.suggestCategory('oat milk', <Category>[dairy, uncategorized]);
      expect(result, 'dairy');
    });
  });
}
