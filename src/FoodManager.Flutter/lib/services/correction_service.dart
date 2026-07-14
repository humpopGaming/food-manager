import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/category_correction.dart';

/// Appends a log of manual drag-and-drop recategorizations to
/// `corrections.json`. Mirrors `SqliteCorrectionService` from the original
/// app, minus the SQLite storage (per the JSON-files persistence choice for
/// this rewrite).
class CorrectionService {
  Future<void> record(CategoryCorrection correction) async {
    final File file = await _file();
    final List<CategoryCorrection> all = await getAll();
    all.add(correction);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(all.map((CategoryCorrection c) => c.toJson()).toList()),
    );
  }

  Future<List<CategoryCorrection>> getAll() async {
    final File file = await _file();
    if (!file.existsSync()) {
      return <CategoryCorrection>[];
    }
    final List<dynamic> raw = jsonDecode(await file.readAsString()) as List<dynamic>;
    return raw.map((dynamic e) => CategoryCorrection.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<File> _file() async {
    final Directory dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'corrections.json'));
  }
}
