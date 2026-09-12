import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/lists/add_item_bar.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

// Spec 015, US3, FR-011: the add bar must stay above the on-screen keyboard
// rather than being obscured by it. `_addItemBar()`'s doc comment claims
// `Scaffold`'s default `resizeToAvoidBottomInset` already handles this since
// `FmAddItemBar` sits in the page's `Column`'s last slot — this test proves
// that claim rather than leaving it "verified by inspection".

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('add bar is pushed above a simulated keyboard inset',
      (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
    });

    const double keyboardHeight = 300;

    await pumpWithRealIO(
      tester,
      MediaQuery(
        data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: keyboardHeight)),
        child: MaterialApp(home: ShoppingListPage(services: services, list: list)),
      ),
    );

    final double screenHeight = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final Rect addBarRect = tester.getRect(find.byType(FmAddItemBar));

    // The bar's bottom edge must sit at or above where the keyboard begins —
    // i.e. it must not be obscured by the simulated keyboard inset.
    expect(addBarRect.bottom, lessThanOrEqualTo(screenHeight - keyboardHeight));
  });
}
