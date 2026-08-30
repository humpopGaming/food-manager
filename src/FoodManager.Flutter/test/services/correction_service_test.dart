import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category_correction.dart';
import 'package:food_manager/services/correction_service.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProviderPlatform extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePathProviderPlatform(this.path);
  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

class FakeEmbedder implements Embedder {
  FakeEmbedder(this._vectors);
  final Map<String, List<double>> _vectors;
  int embedCallCount = 0;

  @override
  Future<List<double>> embed(String text) async {
    embedCallCount++;
    return _vectors[text] ?? <double>[];
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('correction_service_test');
    PathProviderPlatform.instance = _FakePathProviderPlatform(tempDir.path);
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('record() populates an L2-normalized embedding from itemName when absent', () async {
    final CorrectionService service = CorrectionService(FakeEmbedder(<String, List<double>>{
      'oat milk': <double>[3, 4, 0], // magnitude 5 -> normalized [0.6, 0.8, 0]
    }));

    await service.record(CategoryCorrection(
      itemName: 'oat milk',
      originalCategoryId: 'a',
      correctedCategoryId: 'b',
      timestamp: DateTime.utc(2026, 8, 21),
    ));

    final List<CategoryCorrection> all = await service.getAll();
    expect(all, hasLength(1));
    expect(all.first.embedding, isNotNull);
    expect(all.first.embedding![0], closeTo(0.6, 1e-9));
    expect(all.first.embedding![1], closeTo(0.8, 1e-9));
  });

  test('an incoming record that already has an embedding is left alone', () async {
    final FakeEmbedder embedder = FakeEmbedder(<String, List<double>>{'oat milk': <double>[1, 0, 0]});
    final CorrectionService service = CorrectionService(embedder);

    await service.record(CategoryCorrection(
      itemName: 'oat milk',
      originalCategoryId: 'a',
      correctedCategoryId: 'b',
      timestamp: DateTime.utc(2026, 8, 21),
      embedding: <double>[0.5, 0.5, 0],
    ));

    expect(embedder.embedCallCount, 0);
    final List<CategoryCorrection> all = await service.getAll();
    expect(all.first.embedding, <double>[0.5, 0.5, 0]);
  });

  test('when the embedder returns an empty vector the correction is still persisted with null embedding', () async {
    final CorrectionService service = CorrectionService(FakeEmbedder(<String, List<double>>{}));

    await service.record(CategoryCorrection(
      itemName: 'unknown item',
      originalCategoryId: 'a',
      correctedCategoryId: 'b',
      timestamp: DateTime.utc(2026, 8, 21),
    ));

    final List<CategoryCorrection> all = await service.getAll();
    expect(all, hasLength(1));
    expect(all.first.embedding, isNull);
  });

  test('getAll() is served from an in-memory cache after the first call', () async {
    final CorrectionService service = CorrectionService(FakeEmbedder(<String, List<double>>{
      'milk': <double>[1, 0, 0],
    }));
    await service.record(CategoryCorrection(
      itemName: 'milk',
      originalCategoryId: 'a',
      correctedCategoryId: 'b',
      timestamp: DateTime.utc(2026, 8, 21),
    ));

    final List<CategoryCorrection> first = await service.getAll();
    // Mutate the file directly on disk; getAll() should still return the
    // cached in-memory list, not re-read.
    final File file = File('${tempDir.path}/corrections.json');
    await file.writeAsString('[]');

    final List<CategoryCorrection> second = await service.getAll();
    expect(second, hasLength(first.length));
    expect(second, hasLength(1));
  });

  test('record() keeps the cache coherent without a re-read', () async {
    final CorrectionService service = CorrectionService(FakeEmbedder(<String, List<double>>{
      'milk': <double>[1, 0, 0],
      'bread': <double>[0, 1, 0],
    }));

    await service.record(CategoryCorrection(
      itemName: 'milk',
      originalCategoryId: 'a',
      correctedCategoryId: 'b',
      timestamp: DateTime.utc(2026, 8, 21),
    ));
    await service.record(CategoryCorrection(
      itemName: 'bread',
      originalCategoryId: 'a',
      correctedCategoryId: 'c',
      timestamp: DateTime.utc(2026, 8, 21),
    ));

    final List<CategoryCorrection> all = await service.getAll();
    expect(all, hasLength(2));
  });

  test('record() does not update the visible correction list when the write fails', () async {
    // Point the documents directory at a path whose parent does not exist,
    // so File.writeAsString throws (no such directory) instead of succeeding.
    final String missingDir = '${tempDir.path}${Platform.pathSeparator}does_not_exist';
    PathProviderPlatform.instance = _FakePathProviderPlatform(missingDir);

    final CorrectionService service = CorrectionService(FakeEmbedder(<String, List<double>>{
      'milk': <double>[1, 0, 0],
    }));

    await expectLater(
      service.record(CategoryCorrection(
        itemName: 'milk',
        originalCategoryId: 'a',
        correctedCategoryId: 'b',
        timestamp: DateTime.utc(2026, 8, 21),
      )),
      throwsA(isA<FileSystemException>()),
    );

    final List<CategoryCorrection> all = await service.getAll();
    expect(all, isEmpty);
  });

  test('mutating the list returned by getAll() does not affect a later getAll() call', () async {
    final CorrectionService service = CorrectionService(FakeEmbedder(<String, List<double>>{
      'milk': <double>[1, 0, 0],
    }));
    await service.record(CategoryCorrection(
      itemName: 'milk',
      originalCategoryId: 'a',
      correctedCategoryId: 'b',
      timestamp: DateTime.utc(2026, 8, 21),
    ));

    final List<CategoryCorrection> first = await service.getAll();
    expect(() => first.add(first.first), throwsUnsupportedError);

    final List<CategoryCorrection> second = await service.getAll();
    expect(second, hasLength(1));
  });
}
