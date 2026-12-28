import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/seed_dictionary.dart';

/// Spec 033 D-8: the model and seed versions are content fingerprints, so a regenerated model or
/// seed list without a regenerated asset fails here. Re-run `tools/categorization/embed_seeds.py`
/// (or `fingerprints.py` if only the fingerprints are stale).
String _sha12(List<int> bytes) => sha256.convert(bytes).toString().substring(0, 12);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final Map<String, dynamic> asset =
      jsonDecode(File('assets/data/seed_embeddings.json').readAsStringSync()) as Map<String, dynamic>;

  test('modelSha matches the shipped model', () {
    expect(asset['modelSha'], _sha12(File('assets/model/model.onnx').readAsBytesSync()));
  });

  test('seedSha matches the shipped labels and items', () {
    // Canonical JSON: keys sorted, no spaces.
    final String canonical = jsonEncode(<String, Object>{
      'items': <Map<String, Object?>>[
        for (final dynamic item in asset['items'] as List<dynamic>)
          <String, Object?>{'label': (item as Map<String, dynamic>)['label'], 'name': item['name']},
      ],
      'labels': asset['labels'] as List<dynamic>,
    });
    expect(asset['seedSha'], _sha12(utf8.encode(canonical)));
  });

  test('SeedDictionary exposes both', () async {
    final SeedDictionary dictionary = await SeedDictionary.load();
    expect(dictionary.modelSha, asset['modelSha']);
    expect(dictionary.seedSha, asset['seedSha']);
  });

  test('an asset without them reads as unknown', () {
    expect(SeedDictionary.empty().modelSha, 'unknown');
    expect(SeedDictionary.empty().seedSha, 'unknown');
  });
}
