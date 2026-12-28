import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/category_correction.dart';
import 'package:food_manager/services/ai_categorization_service.dart';
import 'package:food_manager/services/correction_service.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/error_reporting_service.dart';
import 'package:food_manager/services/seed_dictionary.dart';

class _EmptyEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

class _NoCorrections implements CorrectionService {
  @override
  Future<List<CategoryCorrection>> getAll() async => <CategoryCorrection>[];

  @override
  Future<void> record(CategoryCorrection correction) async {}
}

void main() {
  test('categorisation reports (rather than silently degrading) when the embedder returns no vector', () async {
    final List<String> reported = <String>[];
    final AiCategorizationService service = AiCategorizationService(
      _EmptyEmbedder(),
      correctionService: _NoCorrections(),
      seedDictionaryLoader: () async => SeedDictionary.empty(),
      onError: (Object error, StackTrace? stack, String context) => reported.add(context),
    );
    final Category dairy =
        Category(id: 'dairy', name: 'Dairy', isSystemDefault: true, createdAt: DateTime.now().toUtc());

    final String id = await service.suggestCategory('milk', <Category>[dairy]);

    expect(id, kUncategorizedId);
    expect(reported, contains('categorization.embedder_unavailable'));
  });

  test('connectivity failures are treated as expected, other errors are not', () {
    expect(ErrorReportingService.isExpectedConnectivityFailure(const SocketException('offline')), isTrue);
    expect(ErrorReportingService.isExpectedConnectivityFailure(TimeoutException('slow')), isTrue);
    // A connection dropped part-way through a response (#144).
    expect(ErrorReportingService.isExpectedConnectivityFailure(const HttpException('Software caused connection abort')), isTrue);
    expect(ErrorReportingService.isExpectedConnectivityFailure(const FormatException('bad json')), isFalse);
    expect(ErrorReportingService.isExpectedConnectivityFailure(StateError('bug')), isFalse);
  });
}
