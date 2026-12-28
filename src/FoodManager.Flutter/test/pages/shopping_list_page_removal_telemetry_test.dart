import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/categorisation_suggestion.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import '../test_support.dart';

class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

// Spec 033: an Item the auto-delete sweep removes is recorded like one the user Deleted.
// One test per file (settleRealIOUntil, test_support.dart).
void main() {
  late Directory documents;
  setUp(() async => documents = await createTempDocumentsDir());

  testWidgets('the auto-delete sweep shares a never-filed Item as unfiled', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      await SettingsService().setShareCategorisationNames(true);
      services = AppServices(
        embedder: _NullEmbedder(),
        telemetryHttpOverride: () => throw const SocketException('offline'),
      );
      list = (await services.listRepository.getAllOrdered()).first;
      final ShoppingListRepository repository = services.shoppingListRepositoryFor(list);
      final DateTime now = DateTime.now().toUtc();
      final ShoppingItem added = await repository.add(
          ShoppingItem(id: '', name: 'Zorbo', categoryId: kUncategorizedId, createdAt: now, updatedAt: now));
      await services.categorisationTelemetryService.itemAdded(
        list.id,
        added,
        const CategorisationResult(
          categoryId: kUncategorizedId,
          similarity: 0.4,
          margin: 0,
          source: SuggestionSource.none,
          nearestCategoryId: null,
          exactSeedMatch: false,
          modelSha: 'unknown',
          seedSha: 'unknown',
        ),
      );
      added
        ..isPurchased = true
        ..checkedAt = now.subtract(const Duration(days: 1));
      await repository.update(added);
    });

    // Not pumpWithRealIO: the sweep's periodic timer has to be in the fake-time zone.
    await tester.pumpWidget(MaterialApp(home: ShoppingListPage(services: services, list: list)));
    await settleRealIO(tester);
    await tester.pump(const Duration(seconds: 21));

    String file(String name) => File('${documents.path}/$name').readAsStringSync();
    bool done() => file('outbox.json').contains('"name": "Zorbo"') && !file('lists.json').contains('Zorbo');
    await settleRealIOUntil(tester, done);
    expect(file('outbox.json'), contains('"outcome": "unfiled"'));
    expect(file('lists.json'), isNot(contains('Zorbo')));

    services.categorisationTelemetryService.dispose();
  });
}
