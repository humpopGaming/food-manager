import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// One entry in the seed grocery dictionary: a curated item name, the
/// generic label it belongs to, and its precomputed L2-normalized embedding.
class SeedEntry {
  SeedEntry({required this.name, required this.label, required this.embedding});

  final String name;
  final String label;

  /// L2-normalized, view into the decoded matrix.
  final Float32List embedding;
}

const int _expectedSchemaVersion = 1;

/// Loads and decodes `assets/data/seed_embeddings.json`. See
/// `contracts/seed-embeddings-asset.md` for the full producer/consumer
/// contract. Fails closed on any malformed input — never throws into the
/// add-item path.
class SeedDictionary {
  SeedDictionary._({
    required this.labels,
    required this.labelEmbeddings,
    required this.entries,
    this.modelSha = 'unknown',
    this.seedSha = 'unknown',
  });

  /// Test-only constructor for building a `SeedDictionary` directly from
  /// in-memory parts, bypassing asset loading/decoding entirely.
  factory SeedDictionary.fromParts({
    required List<String> labels,
    required List<List<double>> labelEmbeddings,
    required List<SeedEntry> entries,
  }) {
    return SeedDictionary._(
      labels: labels,
      labelEmbeddings: labelEmbeddings.map(Float32List.fromList).toList(),
      entries: entries,
    );
  }

  /// Loads and decodes the shipped asset. On any missing/malformed/corrupt
  /// input, logs and returns [SeedDictionary.empty] rather than throwing —
  /// categorization then degrades to corrections + category names, i.e. no
  /// worse than the pre-feature behaviour.
  static Future<SeedDictionary> load([AssetBundle? bundle]) async {
    final AssetBundle effectiveBundle = bundle ?? rootBundle;
    try {
      final String raw = await effectiveBundle.loadString('assets/data/seed_embeddings.json');
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        debugPrint('SeedDictionary: asset root is not a JSON object, degrading to empty');
        return empty();
      }
      final Map<String, dynamic> json = decoded;

      final int? version = json['version'] as int?;
      if (version != _expectedSchemaVersion) {
        debugPrint('SeedDictionary: unexpected version $version (expected $_expectedSchemaVersion), degrading to empty');
        return empty();
      }

      final int? dim = json['dim'] as int?;
      if (dim == null || dim <= 0) {
        debugPrint('SeedDictionary: missing/invalid dim, degrading to empty');
        return empty();
      }

      final List<dynamic>? rawLabels = json['labels'] as List<dynamic>?;
      final String? labelEmbeddingsB64 = json['labelEmbeddings'] as String?;
      final List<dynamic>? rawItems = json['items'] as List<dynamic>?;
      final String? itemEmbeddingsB64 = json['itemEmbeddings'] as String?;
      if (rawLabels == null || labelEmbeddingsB64 == null || rawItems == null || itemEmbeddingsB64 == null) {
        debugPrint('SeedDictionary: missing required field(s), degrading to empty');
        return empty();
      }

      // Eagerly validate/materialize into a concrete List<String> here, inside
      // this try/catch. `rawLabels.cast<String>()` alone would produce a lazy
      // view whose CastError on a non-String entry only throws on first
      // access — which can happen later in ai_categorization_service.dart's
      // _recomputeLabelResolution(), a call site with no try/catch. Doing the
      // check eagerly keeps the "fails closed, never throws into the
      // add-item path" guarantee intact.
      final List<String> labels = List<String>.from(rawLabels);
      final List<Float32List>? labelMatrix = _decodeMatrix(labelEmbeddingsB64, labels.length, dim);
      if (labelMatrix == null) {
        debugPrint('SeedDictionary: labelEmbeddings byte-length mismatch, degrading to empty');
        return empty();
      }

      final List<Map<String, dynamic>> items = rawItems.cast<Map<String, dynamic>>();
      final List<Float32List>? itemMatrix = _decodeMatrix(itemEmbeddingsB64, items.length, dim);
      if (itemMatrix == null) {
        debugPrint('SeedDictionary: itemEmbeddings byte-length mismatch, degrading to empty');
        return empty();
      }

      final List<SeedEntry> entries = <SeedEntry>[];
      for (int i = 0; i < items.length; i++) {
        final String? name = items[i]['name'] as String?;
        final String? label = items[i]['label'] as String?;
        if (name == null || label == null) {
          debugPrint('SeedDictionary: item $i missing name/label, degrading to empty');
          return empty();
        }
        entries.add(SeedEntry(name: name, label: label, embedding: itemMatrix[i]));
      }

      final Object? modelSha = json['modelSha'];
      final Object? seedSha = json['seedSha'];
      return SeedDictionary._(
        labels: labels,
        labelEmbeddings: labelMatrix,
        entries: entries,
        modelSha: modelSha is String ? modelSha : 'unknown',
        seedSha: seedSha is String ? seedSha : 'unknown',
      );
    } catch (e, st) {
      debugPrint('SeedDictionary: load failed ($e), degrading to empty\n$st');
      return empty();
    }
  }

  /// Graceful degradation: no seed boost, categorization falls back to
  /// corrections + category names only.
  static SeedDictionary empty() =>
      SeedDictionary._(labels: <String>[], labelEmbeddings: <Float32List>[], entries: <SeedEntry>[]);

  final List<String> labels;
  final List<Float32List> labelEmbeddings;
  final List<SeedEntry> entries;

  /// Content fingerprints of the model and seed list this asset was generated from (spec 033).
  final String modelSha;
  final String seedSha;

  bool get isEmpty => entries.isEmpty && labels.isEmpty;
}

/// Decodes a base64 little-endian float32 matrix into [rowCount] rows of
/// [dim] doubles each, returning null (rather than throwing) if the decoded
/// byte length doesn't exactly match `rowCount * dim * 4`.
List<Float32List>? _decodeMatrix(String base64Data, int rowCount, int dim) {
  final Uint8List bytes;
  try {
    bytes = base64Decode(base64Data);
  } catch (_) {
    return null;
  }
  final int expectedBytes = rowCount * dim * 4;
  if (bytes.lengthInBytes != expectedBytes) {
    return null;
  }
  if (rowCount == 0) {
    return <Float32List>[];
  }
  final Float32List flat = bytes.buffer.asFloat32List(bytes.offsetInBytes, rowCount * dim);
  final List<Float32List> rows = <Float32List>[];
  for (int i = 0; i < rowCount; i++) {
    rows.add(Float32List.sublistView(flat, i * dim, (i + 1) * dim));
  }
  return rows;
}
