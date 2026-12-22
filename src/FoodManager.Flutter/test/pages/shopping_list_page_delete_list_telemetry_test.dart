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

import '../test_support.dart';

class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

// Spec 033: deleting a Shopping List records its Items like Deleting them.
// One test per file (settleRealIOUntil, test_support.dart).
void main() {
  late Directory documents;
  setUp(() async => documents = await createTempDocumentsDir());

  testWidgets('deleting a list records what was on it before it goes', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      await SettingsService().setShareCategorisationNames(true);
      services = AppServices(
        embedder: _NullEmbedder(),
        telemetryHttpOverride: () => throw const SocketException('offline'),
      );
      list = await services.listRepository.create('Hardware Store');
      final DateTime now = DateTime.now().toUtc();
      final ShoppingItem added = await services.shoppingListRepositoryFor(list).add(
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
    });

    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
    await settleRealIO(tester);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Delete List'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Yes, Delete List'));

    String file(String name) => File('${documents.path}/$name').readAsStringSync();
    bool done() => file('outbox.json').contains('"name": "Zorbo"') && !file('lists.json').contains('Hardware Store');
    await settleRealIOUntil(tester, done);
    expect(file('outbox.json'), contains('"outcome": "unfiled"'));
    expect(file('lists.json'), isNot(contains('Hardware Store')));

    services.categorisationTelemetryService.dispose();
  });
}
