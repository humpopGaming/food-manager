import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/lists/add_item_bar.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';

import '../test_support.dart';

class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('on an empty list, the bottom of the empty state can scroll clear of the add-item bar',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(embedder: _NullEmbedder());
      list = (await services.listRepository.getAllOrdered()).first;
    });
    addTearDown(services.categorisationOutcomeTracker.dispose);
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
    await settleRealIO(tester);

    final Finder tip = find.textContaining('voice restock', findRichText: true);
    expect(tip, findsOneWidget);
    await tester.drag(find.text('Your shopping list is empty'), const Offset(0, -2000));
    await settleRealIO(tester);

    final double tipBottom = tester.getRect(tip).bottom;
    final double barTop = tester.getRect(find.byType(FmAddItemBar)).top;
    expect(tipBottom, lessThanOrEqualTo(barTop));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
