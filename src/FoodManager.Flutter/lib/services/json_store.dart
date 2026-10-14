import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Loads and persists a single JSON document backing a repository, seeding it
/// from a bundled asset the first time it's read. Mirrors the read/seed/write
/// pattern shared by `JsonShoppingListService`/`JsonCategoryService` in the
/// original app, with writes serialized through a chained [Future] instead of
/// a semaphore (Dart's single-isolate model gives the same "no interleaved
/// writes" guarantee without needing an explicit lock primitive).
class JsonStore {
  JsonStore({required this.fileName, required this.seedAssetPath});

  final String fileName;
  final String seedAssetPath;

  Future<void> _writeChain = Future<void>.value();
  File? _file;

  Future<File> _resolveFile() async {
    if (_file != null) {
      return _file!;
    }
    final Directory dir = await getApplicationDocumentsDirectory();
    _file = File(p.join(dir.path, fileName));
    return _file!;
  }

  /// Reads the document, seeding it from the bundled asset on first run.
  Future<Map<String, dynamic>> read() async {
    final File file = await _resolveFile();
    if (!file.existsSync()) {
      final String seed = await rootBundle.loadString(seedAssetPath);
      await file.parent.create(recursive: true);
      await _writeAtomically(file, seed);
      return jsonDecode(seed) as Map<String, dynamic>;
    }
    final String contents = await _onWindowsRetry(file.readAsString);
    return jsonDecode(contents) as Map<String, dynamic>;
  }

  /// Serializes [mutate] against the current document and writes the result,
  /// queuing behind any writes already in flight.
  Future<T> update<T>(
    Future<T> Function(Map<String, dynamic> document) mutate,
  ) {
    final Future<T> result = _writeChain.then((_) => _readMutateWrite(mutate));
    // Keep the chain moving even if this update fails — only `result` (the
    // Future returned to this call's caller) should surface the error.
    _writeChain = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  /// Replaces the whole document without reading it first — the only way to
  /// recover a file that [read] can no longer parse.
  Future<void> overwrite(Map<String, dynamic> document) {
    final Future<void> result = _writeChain.then((_) async {
      final File file = await _resolveFile();
      await file.parent.create(recursive: true);
      await _writeAtomically(file, const JsonEncoder.withIndent('  ').convert(document));
    });
    _writeChain = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<T> _readMutateWrite<T>(
    Future<T> Function(Map<String, dynamic> document) mutate,
  ) async {
    final Map<String, dynamic> document = await read();
    final T value = await mutate(document);
    await _writeAtomically(await _resolveFile(), const JsonEncoder.withIndent('  ').convert(document));
    return value;
  }

  // Write-then-rename, so a concurrent read() — from this or another JsonStore
  // on the same file — sees the old or the new document, never the truncated
  // file an in-place write leaves mid-flight. It also means an app killed
  // mid-save keeps the previous document intact.
  Future<void> _writeAtomically(File file, String contents) async {
    final File temp = File('${file.path}.${identityHashCode(this)}-${_tempCounter++}.tmp');
    await temp.writeAsString(contents, flush: true);
    try {
      await _onWindowsRetry(() => temp.rename(file.path));
    } on FileSystemException {
      await temp.delete().catchError((Object _) => temp);
      rethrow;
    }
  }

  int _tempCounter = 0;

  // Windows (where tests run) refuses to rename over a file another handle has
  // open, and to open one mid-rename, so retry briefly there. Android, the only
  // shipping target, never hits this.
  static Future<T> _onWindowsRetry<T>(Future<T> Function() action) async {
    for (int attempt = 0;; attempt++) {
      try {
        return await action();
      } on FileSystemException {
        if (!Platform.isWindows || attempt >= 50) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
  }
}
