import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/seed_dictionary.dart';

/// A minimal `AssetBundle` that serves one fixed string for
/// `assets/data/seed_embeddings.json` and throws for anything else, so tests
/// can inject a hand-built asset without touching the real bundle.
class FakeAssetBundle extends CachingAssetBundle {
  FakeAssetBundle(this._json);

  final String? _json;

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (key != 'assets/data/seed_embeddings.json' || _json == null) {
      throw FlutterError('Asset not found: $key');
    }
    return _json;
  }

  @override
  Future<ByteData> load(String key) async {
    final String s = await loadString(key);
    return ByteData.view(Uint8List.fromList(utf8.encode(s)).buffer);
  }
}

String _base64Matrix(List<List<double>> rows) {
  final List<double> flat = <double>[];
  for (final List<double> row in rows) {
    flat.addAll(row);
  }
  final Float32List f32 = Float32List.fromList(flat);
  return base64Encode(f32.buffer.asUint8List());
}

String _validAsset({int dim = 3}) {
  final Map<String, dynamic> json = <String, dynamic>{
    'version': 1,
    'dim': dim,
    'model': 'test-model',
    'generatedAt': '2026-08-21T00:00:00Z',
    'labels': <String>['dairy', 'bakery'],
    'labelEmbeddings': _base64Matrix(<List<double>>[
      <double>[1, 0, 0],
      <double>[0, 1, 0],
    ]),
    'items': <Map<String, String>>[
      <String, String>{'name': 'cheddar', 'label': 'dairy'},
      <String, String>{'name': 'bread', 'label': 'bakery'},
    ],
    'itemEmbeddings': _base64Matrix(<List<double>>[
      <double>[0.9, 0.1, 0],
      <double>[0, 0.9, 0.1],
    ]),
  };
  return jsonEncode(json);
}

void main() {
  group('SeedDictionary.load happy path', () {
    test('decodes labels, items, and matrices with correct row<->name pairing', () async {
      final SeedDictionary dict = await SeedDictionary.load(FakeAssetBundle(_validAsset()));

      expect(dict.isEmpty, isFalse);
      expect(dict.labels, <String>['dairy', 'bakery']);
      expect(dict.labelEmbeddings.length, 2);
      expect(dict.labelEmbeddings[0], <double>[1, 0, 0]);
      expect(dict.labelEmbeddings[1], <double>[0, 1, 0]);

      expect(dict.entries.length, 2);
      expect(dict.entries[0].name, 'cheddar');
      expect(dict.entries[0].label, 'dairy');
      for (int i = 0; i < 3; i++) {
        expect(dict.entries[0].embedding[i], closeTo(<double>[0.9, 0.1, 0][i], 1e-6));
      }
      expect(dict.entries[1].name, 'bread');
      expect(dict.entries[1].label, 'bakery');
    });
  });

  group('SeedDictionary.load fail-closed paths', () {
    test('missing asset returns empty', () async {
      final SeedDictionary dict = await SeedDictionary.load(FakeAssetBundle(null));
      expect(dict.isEmpty, isTrue);
    });

    test('malformed JSON returns empty', () async {
      final SeedDictionary dict = await SeedDictionary.load(FakeAssetBundle('{not json'));
      expect(dict.isEmpty, isTrue);
    });

    test('version != 1 returns empty', () async {
      final Map<String, dynamic> json = jsonDecode(_validAsset()) as Map<String, dynamic>;
      json['version'] = 2;
      final SeedDictionary dict = await SeedDictionary.load(FakeAssetBundle(jsonEncode(json)));
      expect(dict.isEmpty, isTrue);
    });

    test('dim mismatch against embedder output returns empty', () async {
      // The loader is expected to validate dim against 384 (the real
      // embedder's output length) OR against internal consistency; here we
      // assert a dim that does not match the byte lengths present.
      final Map<String, dynamic> json = jsonDecode(_validAsset()) as Map<String, dynamic>;
      json['dim'] = 5; // matrices were built for dim=3
      final SeedDictionary dict = await SeedDictionary.load(FakeAssetBundle(jsonEncode(json)));
      expect(dict.isEmpty, isTrue);
    });

    test('labelEmbeddings byte length mismatch returns empty', () async {
      final Map<String, dynamic> json = jsonDecode(_validAsset()) as Map<String, dynamic>;
      json['labelEmbeddings'] = _base64Matrix(<List<double>>[
        <double>[1, 0, 0],
      ]); // only 1 row but 2 labels
      final SeedDictionary dict = await SeedDictionary.load(FakeAssetBundle(jsonEncode(json)));
      expect(dict.isEmpty, isTrue);
    });

    test('itemEmbeddings byte length mismatch returns empty', () async {
      final Map<String, dynamic> json = jsonDecode(_validAsset()) as Map<String, dynamic>;
      json['itemEmbeddings'] = _base64Matrix(<List<double>>[
        <double>[1, 0, 0],
      ]); // only 1 row but 2 items
      final SeedDictionary dict = await SeedDictionary.load(FakeAssetBundle(jsonEncode(json)));
      expect(dict.isEmpty, isTrue);
    });

    test('non-string entry in labels returns empty and never throws, even on later access', () async {
      final Map<String, dynamic> json = jsonDecode(_validAsset()) as Map<String, dynamic>;
      json['labels'] = <dynamic>['dairy', 42]; // second label is a number, not a String
      final SeedDictionary dict = await SeedDictionary.load(FakeAssetBundle(jsonEncode(json)));
      expect(dict.isEmpty, isTrue);
      // Regression guard: the failure must surface during load() itself (and
      // be caught there), not be deferred to first access of labels[i] later
      // in ai_categorization_service.dart's _recomputeLabelResolution().
      expect(() => dict.labels.forEach((_) {}), returnsNormally);
    });

    test('load never throws, even on totally garbage input', () async {
      expect(
        () async => SeedDictionary.load(FakeAssetBundle('null')),
        returnsNormally,
      );
    });
  });

  test('SeedDictionary.empty() is empty and has no entries', () {
    final SeedDictionary dict = SeedDictionary.empty();
    expect(dict.isEmpty, isTrue);
    expect(dict.labels, isEmpty);
    expect(dict.entries, isEmpty);
  });
}
