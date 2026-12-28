import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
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

  testWidgets('on a phone, an empty list shows the tip, the staples and the add bar without scrolling',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(embedder: _NullEmbedder());
      await services.featureTips.hydrate();
      list = (await services.listRepository.getAllOrdered()).first;
    });
    addTearDown(services.categorisationTelemetryService.dispose);
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
    await settleRealIO(tester);

    // One tip only: the one-line tip at the top.
    expect(find.byType(FmTipBanner), findsOneWidget);
    expect(find.textContaining('voice restock', findRichText: true), findsNothing);

    // Nothing to scroll: the last staple sits above the floating add bar as the page opens.
    final double lastStapleBottom = tester.getRect(find.text(FmShoppingEmptyState.staples.last)).bottom;
    final double barTop = tester.getRect(find.byType(FmAddItemBar)).top;
    expect(lastStapleBottom, lessThanOrEqualTo(barTop));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
