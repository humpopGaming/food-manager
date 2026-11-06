import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/category_correction.dart';
import 'package:food_manager/services/ai_categorization_service.dart';
import 'package:food_manager/services/correction_service.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:integration_test/integration_test.dart';

/// SC-001 (accuracy) + SC-004 (latency) + SC-002 (determinism), all against
/// the real ONNX model and the real shipped seed asset — the only place
/// these can be meaningfully measured (research.md §8).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<List<Category>> loadDefaultCategories() async {
    final String raw = await rootBundle.loadString('assets/data/categories.json');
    final Map<String, dynamic> doc = jsonDecode(raw) as Map<String, dynamic>;
    return (doc['categories'] as List<dynamic>)
        .map((dynamic e) => Category.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// A CorrectionService whose getAll() is fixed to whatever is passed in
  /// and whose record() is a no-op — used for the zero-corrections accuracy
  /// fixture (US1 is defined against a fresh install with no correction
  /// history) without touching the real on-device corrections.json.
  test('SC-001 accuracy + SC-004 latency: fresh install, zero corrections', () async {
    final List<Category> categories = await loadDefaultCategories();
    final Embedder embedder = Embedder();
    final AiCategorizationService service = AiCategorizationService(
      embedder,
      correctionService: _EmptyCorrectionService(),
    );

    final String raw = await rootBundle.loadString('integration_test/fixtures/categorization_accuracy.json');
    final Map<String, dynamic> fixture = jsonDecode(raw) as Map<String, dynamic>;
    final List<dynamic> cases = fixture['cases'] as List<dynamic>;
    expect(cases, isNotEmpty);

    final Map<String, String> nameById = <String, String>{for (final Category c in categories) c.id: c.name};

    int passed = 0;
    final List<int> latenciesMs = <int>[];
    final List<String> mismatches = <String>[];

    // Warm the embedder once (cold model load, ~5-6s, pre-existing and
    // excluded from the latency gate per quickstart.md §6) before timing.
    await service.suggestCategory('warmup', categories);

    for (final dynamic c in cases) {
      final Map<String, dynamic> testCase = c as Map<String, dynamic>;
      final String item = testCase['item'] as String;
      final String expected = testCase['expected'] as String;

      final Stopwatch sw = Stopwatch()..start();
      final String resultId = await service.suggestCategory(item, categories);
      sw.stop();
      latenciesMs.add(sw.elapsedMilliseconds);

      final String resultName = nameById[resultId] ?? 'Uncategorized';
      if (resultName == expected) {
        passed++;
      } else {
        mismatches.add('"$item": expected $expected, got $resultName');
      }
    }

    for (final String m in mismatches) {
      // ignore: avoid_print
      print('MISMATCH $m');
    }

    latenciesMs.sort();
    final int n = latenciesMs.length;
    final int medianMs = latenciesMs[n ~/ 2];
    final int p95Ms = latenciesMs[((n * 0.95).floor()).clamp(0, n - 1)];
    // ignore: avoid_print
    print('latency ms: min=${latenciesMs.first} median=$medianMs p95=$p95Ms');

    final double accuracy = passed / cases.length;
    // ignore: avoid_print
    print('accuracy: $passed/${cases.length} = ${(accuracy * 100).toStringAsFixed(1)}%');

    expect(accuracy, greaterThanOrEqualTo(0.80), reason: 'SC-001: aggregate accuracy must be >= 80%');
    expect(medianMs, lessThanOrEqualTo(300), reason: 'SC-004: median suggestion latency must be <= ~300ms warm');
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('not-sure outcome: gibberish is left Uncategorised, not given a category', () async {
    final List<Category> categories = await loadDefaultCategories();
    final AiCategorizationService service = AiCategorizationService(
      Embedder(),
      correctionService: _EmptyCorrectionService(),
    );

    final String raw = await rootBundle.loadString('integration_test/fixtures/categorization_accuracy.json');
    final Map<String, dynamic> fixture = jsonDecode(raw) as Map<String, dynamic>;
    final List<String> gibberish = (fixture['gibberish'] as List<dynamic>).cast<String>();
    expect(gibberish, isNotEmpty);

    final Map<String, String> nameById = <String, String>{for (final Category c in categories) c.id: c.name};
    final List<String> categorised = <String>[];
    for (final String item in gibberish) {
      final String resultId = await service.suggestCategory(item, categories);
      if (resultId != kUncategorizedId) {
        categorised.add('"$item" -> ${nameById[resultId]}');
      }
    }
    expect(categorised, isEmpty, reason: 'gibberish must stay Uncategorised: $categorised');
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('SC-002: a correction is suggested deterministically on exact re-add', () async {
    final List<Category> categories = await loadDefaultCategories();
    final Category fridgeTarget = categories.firstWhere((Category c) => c.name == 'Dairy');
    final Category original = categories.firstWhere((Category c) => c.name == 'Household');

    final Embedder embedder = Embedder();
    final CorrectionService correctionService = CorrectionService(embedder);
    await correctionService.record(CategoryCorrection(
      itemName: 'oat milk',
      originalCategoryId: original.id,
      correctedCategoryId: fridgeTarget.id,
      timestamp: DateTime.now().toUtc(),
    ));

    final AiCategorizationService service = AiCategorizationService(embedder, correctionService: correctionService);

    for (int i = 0; i < 10; i++) {
      final String resultId = await service.suggestCategory('oat milk', categories);
      expect(resultId, fridgeTarget.id, reason: 'SC-002: corrected category must be suggested 100% of the time');
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}

class _EmptyCorrectionService implements CorrectionService {
  @override
  Future<List<CategoryCorrection>> getAll() async => <CategoryCorrection>[];

  @override
  Future<void> record(CategoryCorrection correction) async {}
}
