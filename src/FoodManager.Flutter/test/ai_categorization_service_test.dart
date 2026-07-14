import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/services/ai_categorization_service.dart';
import 'package:food_manager/services/embedder.dart';

/// Returns a fixed embedding per input string so the categorizer's
/// thresholding/cosine-similarity logic can be tested without a real ONNX
/// model.
class FakeEmbedder implements Embedder {
  FakeEmbedder(this._vectors);

  final Map<String, List<double>> _vectors;

  @override
  Future<List<double>> embed(String text) async => _vectors[text] ?? <double>[0, 0, 0];
}

void main() {
  final Category dairy = Category(
    id: 'dairy',
    name: 'Dairy',
    displayOrder: 0,
    isSystemDefault: true,
    createdAt: DateTime.now().toUtc(),
  );
  final Category uncategorized = Category(
    id: kUncategorizedId,
    name: 'Uncategorized',
    displayOrder: 1,
    isSystemDefault: true,
    createdAt: DateTime.now().toUtc(),
  );

  test('suggests the closest category above the confidence threshold', () async {
    final FakeEmbedder embedder = FakeEmbedder(<String, List<double>>{
      'Dairy': <double>[1, 0, 0],
      'Milk': <double>[0.9, 0.1, 0],
    });
    final AiCategorizationService service = AiCategorizationService(embedder);

    final String result = await service.suggestCategory('Milk', <Category>[dairy, uncategorized]);

    expect(result, 'dairy');
  });

  test('falls back to Uncategorized when no category clears the threshold', () async {
    final FakeEmbedder embedder = FakeEmbedder(<String, List<double>>{
      'Dairy': <double>[1, 0, 0],
      'Wrench': <double>[0, 1, 0],
    });
    final AiCategorizationService service = AiCategorizationService(embedder);

    final String result = await service.suggestCategory('Wrench', <Category>[dairy, uncategorized]);

    expect(result, kUncategorizedId);
  });

  test('blank item name short-circuits to Uncategorized', () async {
    final AiCategorizationService service = AiCategorizationService(FakeEmbedder(<String, List<double>>{}));

    final String result = await service.suggestCategory('   ', <Category>[dairy, uncategorized]);

    expect(result, kUncategorizedId);
  });
}
