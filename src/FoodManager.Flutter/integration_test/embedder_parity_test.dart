import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:integration_test/integration_test.dart';

/// Proves the Dart `Embedder` reproduces the Python tokenizer's output
/// (tools/categorization/tokenizer.py) to cosine >= 0.999. This is the
/// contract underpinning every seed embedding: if this test is red, the
/// seed asset was generated in a different embedding neighbourhood than
/// runtime item vectors, and no accuracy number downstream can be trusted
/// (research.md §7).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('Dart embedder reproduces Python-computed parity vectors', () async {
    // Integration tests run inside the on-device Dart runtime, which has no
    // access to the host repo's filesystem — the fixture must be loaded via
    // rootBundle, which means it's registered as a (negligibly small, ~2KB)
    // asset in pubspec.yaml purely so this test can read it on-device.
    final String raw = await rootBundle.loadString('test/fixtures/parity_vectors.json');
    final Map<String, dynamic> fixture = jsonDecode(raw) as Map<String, dynamic>;
    final List<dynamic> cases = fixture['cases'] as List<dynamic>;
    expect(cases, isNotEmpty);

    final Embedder embedder = Embedder();
    final List<String> failures = <String>[];

    for (final dynamic c in cases) {
      final Map<String, dynamic> testCase = c as Map<String, dynamic>;
      final String text = testCase['text'] as String;
      final String expectedB64 = testCase['embedding'] as String;
      final Uint8List expectedBytes = base64Decode(expectedB64);
      final Float32List expected = expectedBytes.buffer.asFloat32List(expectedBytes.offsetInBytes);

      final List<double> actual = await embedder.embed(text);
      expect(actual, isNotEmpty, reason: 'embedder returned empty vector for "$text"');

      final double sim = _cosine(actual, expected);
      if (sim < 0.999) {
        failures.add('"$text": cosine=$sim');
      }
      // ignore: avoid_print
      print('parity "$text": cosine=$sim');
    }

    expect(failures, isEmpty, reason: 'Tokenizer parity failures:\n${failures.join('\n')}');
  });
}

double _cosine(List<double> a, List<double> b) {
  double dot = 0;
  double magA = 0;
  double magB = 0;
  final int len = math.min(a.length, b.length);
  for (int i = 0; i < len; i++) {
    dot += a[i] * b[i];
    magA += a[i] * a[i];
    magB += b[i] * b[i];
  }
  final double denom = math.sqrt(magA) * math.sqrt(magB);
  if (denom < 1e-12) {
    return 0;
  }
  return dot / denom;
}
