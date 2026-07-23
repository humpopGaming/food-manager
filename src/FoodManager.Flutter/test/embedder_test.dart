import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/embedder.dart';

double _cosine(List<double> a, List<double> b) {
  double dot = 0, magA = 0, magB = 0;
  for (int i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    magA += a[i] * a[i];
    magB += b[i] * b[i];
  }
  return dot / (math.sqrt(magA) * math.sqrt(magB));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('embed returns a 384-dim vector', () async {
    final Embedder embedder = Embedder();

    final List<double> vector = await embedder.embed('Milk');

    expect(vector, hasLength(384));
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('semantically related words score closer than unrelated ones', () async {
    final Embedder embedder = Embedder();

    final List<double> milk = await embedder.embed('Milk');
    final List<double> dairy = await embedder.embed('Dairy');
    final List<double> lightbulb = await embedder.embed('Lightbulb');

    expect(_cosine(milk, dairy), greaterThan(_cosine(milk, lightbulb)));
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('concurrent embed calls each return their own correct vector', () async {
    final Embedder embedder = Embedder();

    final List<List<double>> results = await Future.wait(<Future<List<double>>>[
      embedder.embed('Milk'),
      embedder.embed('Bread'),
      embedder.embed('Soap'),
    ]);
    final List<double> sequentialMilk = await embedder.embed('Milk');

    expect(results[0], equals(sequentialMilk));
    expect(results[1], isNot(equals(results[0])));
    expect(results[2], isNot(equals(results[0])));
  }, timeout: const Timeout(Duration(seconds: 30)));
}
