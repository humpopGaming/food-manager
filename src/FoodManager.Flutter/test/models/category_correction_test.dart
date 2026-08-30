import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category_correction.dart';

void main() {
  group('CategoryCorrection embedding', () {
    test('round-trips through toJson/fromJson', () {
      final CategoryCorrection correction = CategoryCorrection(
        itemName: 'oat milk',
        originalCategoryId: 'a',
        correctedCategoryId: 'b',
        timestamp: DateTime.utc(2026, 8, 21, 10, 4),
        embedding: <double>[0.1, -0.2, 0.3],
      );

      final Map<String, dynamic> json = correction.toJson();
      final CategoryCorrection restored = CategoryCorrection.fromJson(json);

      expect(restored.embedding, <double>[0.1, -0.2, 0.3]);
    });

    test('embedding key is omitted entirely from toJson() when null', () {
      final CategoryCorrection correction = CategoryCorrection(
        itemName: 'oat milk',
        originalCategoryId: 'a',
        correctedCategoryId: 'b',
        timestamp: DateTime.utc(2026, 8, 21),
      );

      expect(correction.toJson().containsKey('embedding'), isFalse);
    });

    test('fromJson tolerates a missing embedding key', () {
      final Map<String, dynamic> json = <String, dynamic>{
        'itemName': 'x',
        'originalCategoryId': 'a',
        'correctedCategoryId': 'b',
        'timestamp': '2026-08-21T00:00:00.000Z',
      };
      final CategoryCorrection restored = CategoryCorrection.fromJson(json);
      expect(restored.embedding, isNull);
    });

    test('fromJson tolerates a null embedding value', () {
      final Map<String, dynamic> json = <String, dynamic>{
        'itemName': 'x',
        'originalCategoryId': 'a',
        'correctedCategoryId': 'b',
        'timestamp': '2026-08-21T00:00:00.000Z',
        'embedding': null,
      };
      final CategoryCorrection restored = CategoryCorrection.fromJson(json);
      expect(restored.embedding, isNull);
    });

    test('the four pre-existing fields are unaffected', () {
      final DateTime ts = DateTime.utc(2026, 8, 21, 10, 4);
      final CategoryCorrection correction = CategoryCorrection(
        itemName: 'oat milk',
        originalCategoryId: 'a',
        correctedCategoryId: 'b',
        timestamp: ts,
      );
      final CategoryCorrection restored = CategoryCorrection.fromJson(correction.toJson());

      expect(restored.itemName, 'oat milk');
      expect(restored.originalCategoryId, 'a');
      expect(restored.correctedCategoryId, 'b');
      expect(restored.timestamp, ts);
    });
  });
}
