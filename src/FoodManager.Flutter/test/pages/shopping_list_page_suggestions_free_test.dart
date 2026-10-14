import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';

import '../test_support.dart';

// Smart item suggestions (#77) are Premium: a free user's add bar must be exactly as before, even
// with a history on the device (for example from before a subscription lapsed).

class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('a free user never sees suggestion chips', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(embedder: _NullEmbedder());
      list = (await services.listRepository.getAllOrdered()).first;
      await services.purchaseHistoryService.record('Milk');
      await services.purchaseHistoryService.record('Milk');
    });
    expect(services.entitlementService.isPremium, isFalse);
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await tester.tap(find.byKey(const Key('fm-add-item-bar-name')));
    await settleRealIO(tester, cycles: 6);
    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'mi');
    await settleRealIO(tester, cycles: 6);

    expect(find.byKey(const Key('fm-add-item-bar-suggestions')), findsNothing);
  });
}
