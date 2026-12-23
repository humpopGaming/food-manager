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

const String _dairy = '00000000-0001-0001-0001-000000000000';

CategorisationResult _result(String categoryId) => CategorisationResult(
      categoryId: categoryId,
      similarity: categoryId == kUncategorizedId ? 0.4 : 0.8,
      margin: 0,
      source: SuggestionSource.seed,
      nearestCategoryId: _dairy,
      exactSeedMatch: false,
      modelSha: 'unknown',
      seedSha: 'unknown',
    );

// Spec 033, FR-004 / FR-011: what a list's Delete recorded is what its undo puts back, so nothing
// is recorded twice. One test per file (settleRealIOUntil, test_support.dart).
void main() {
  late Directory documents;
  setUp(() async => documents = await createTempDocumentsDir());

  testWidgets('delete a list, undo, delete again: each Item is recorded once and none is lost', (tester) async {
    AppServices newServices() => AppServices(
          embedder: _NullEmbedder(),
          telemetryHttpOverride: () => throw const SocketException('offline'),
        );
    late final AppServices services;
    late final ShoppingList list;
    Future<void> add(String name, String categoryId) async {
      final DateTime now = DateTime.now().toUtc();
      final ShoppingItem added = await services
          .shoppingListRepositoryFor(list)
          .add(ShoppingItem(id: '', name: name, categoryId: categoryId, createdAt: now, updatedAt: now));
      await services.categorisationTelemetryService.itemAdded(list.id, added, _result(categoryId));
    }

    await tester.runAsync(() async {
      await SettingsService().setShareCategorisationNames(true);
      services = newServices();
      list = await services.listRepository.create('Hardware Store');
      await add('Milk', _dairy); // pending
      await add('Zorbo', kUncategorizedId); // not sure
    });

    ShoppingList? deleted;
    await pumpWithRealIO(
      tester,
      MaterialApp(home: ShoppingListPage(services: services, list: list, onDeleted: (ShoppingList l) => deleted = l)),
    );
    await settleRealIO(tester);
    // Arrives after the page read the list, as a synced or voice Item does.
    await tester.runAsync(() async {
      final DateTime now = DateTime.now().toUtc();
      await services.shoppingListRepositoryFor(list).add(
          ShoppingItem(id: '', name: 'Nails', categoryId: kUncategorizedId, createdAt: now, updatedAt: now));
    });
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Delete List'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Yes, Delete List'));
    String file(String name) => File('${documents.path}/$name').readAsStringSync();
    await settleRealIOUntil(tester, () => deleted != null && file('outbox.json').contains('"name": "Zorbo"'));
    services.categorisationTelemetryService.dispose();

    await tester.runAsync(() async {
      // Undo, then a fresh start of the app, then the list is deleted again.
      await services.listRepository.restore(deleted!);
      final AppServices restarted = newServices();
      await restarted.categorisationTelemetryService.start();
      final ShoppingList back = await restarted.listRepository.getById(list.id);
      expect(back.items.map((ShoppingItem i) => i.name), <String>['Milk', 'Zorbo', 'Nails']);
      await restarted.categorisationTelemetryService.itemsDiscarded(back.id, back.items);
      restarted.categorisationTelemetryService.dispose();

      final List<Map<String, dynamic>> records = <Map<String, dynamic>>[
        for (final r in await restarted.outboxRepository.list()) <String, dynamic>{'type': r.type, ...r.payload},
      ];
      expect(records.where((r) => r['outcome'] == 'accepted'), hasLength(1));
      expect(records.where((r) => r['outcome'] == 'unfiled').map((r) => r['name']), <String>['Zorbo']);
    });
  });
}
