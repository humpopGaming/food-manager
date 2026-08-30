import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/category_correction.dart';
import 'embedder.dart';

/// Appends a log of manual drag-and-drop recategorizations to
/// `corrections.json`. Mirrors `SqliteCorrectionService` from the original
/// app, minus the SQLite storage (per the JSON-files persistence choice for
/// this rewrite).
///
/// Each recorded correction is embedded (L2-normalized) so
/// `AiCategorizationService` can read it back as a weight-1.0 k-NN
/// neighbour (research.md §9) — the gap this whole feature exists to close.
class CorrectionService {
  CorrectionService(this._embedder);

  final Embedder _embedder;
  List<CategoryCorrection>? _cache;

  Future<void> record(CategoryCorrection correction) async {
    final CategoryCorrection toStore = correction.embedding != null ? correction : await _withEmbedding(correction);

    final List<CategoryCorrection> current = await getAll();
    final List<CategoryCorrection> all = List<CategoryCorrection>.of(current)..add(toStore);

    final File file = await _file();
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(all.map((CategoryCorrection c) => c.toJson()).toList()),
    );

    // Only reflect the correction in the cache once the write has actually
    // succeeded — if writeAsString throws above, _cache must stay untouched
    // so an unpersisted correction doesn't silently vanish on next launch
    // while behaving as if it were saved for the rest of this session.
    _cache = all;
  }

  Future<List<CategoryCorrection>> getAll() async {
    final List<CategoryCorrection>? cached = _cache;
    if (cached != null) {
      // Defensive copy: callers must not be able to corrupt internal state
      // by mutating (sort/add/removeWhere) the list they get back.
      return List<CategoryCorrection>.unmodifiable(cached);
    }

    final File file = await _file();
    if (!file.existsSync()) {
      _cache = <CategoryCorrection>[];
      return List<CategoryCorrection>.unmodifiable(_cache!);
    }
    final List<dynamic> raw = jsonDecode(await file.readAsString()) as List<dynamic>;
    _cache = raw.map((dynamic e) => CategoryCorrection.fromJson(e as Map<String, dynamic>)).toList();
    return List<CategoryCorrection>.unmodifiable(_cache!);
  }

  Future<CategoryCorrection> _withEmbedding(CategoryCorrection correction) async {
    final List<double> raw = await _embedder.embed(correction.itemName.trim());
    if (raw.isEmpty) {
      // Losing a user's explicit correction is never acceptable; losing its
      // k-NN contribution is. Persist without an embedding rather than throw.
      return correction;
    }
    return CategoryCorrection(
      itemName: correction.itemName,
      originalCategoryId: correction.originalCategoryId,
      correctedCategoryId: correction.correctedCategoryId,
      timestamp: correction.timestamp,
      embedding: _normalize(raw),
    );
  }

  static List<double> _normalize(List<double> v) {
    final double magnitude = math.sqrt(v.fold<double>(0, (double sum, double x) => sum + x * x));
    if (magnitude < 1e-8) {
      return v;
    }
    return v.map((double x) => x / magnitude).toList();
  }

  Future<File> _file() async {
    final Directory dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'corrections.json'));
  }
}
