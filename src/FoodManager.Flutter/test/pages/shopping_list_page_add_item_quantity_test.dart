import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';

import '../test_support.dart';

// Spec 015, US3 (item 4): `FmAddItemBar` is wired into the shopping-list
// page — the chosen quantity threads into the created `ShoppingItem`, the
// bar resets to quantity 1 after add (name-field focus/keyboard retention
// is 014 P1-1's own concern, not re-asserted here), and the AI-suggestion
// toast still fires (existing behaviour, unchanged by this wiring).

/// Always reports "no embedding available" — this test checks the add
/// path's quantity threading, not AI suggestion quality. Matches
/// shopping_list_page_reorder_test.dart's identical precedent.
class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets(
      'adding an item via the add bar with quantity 3 creates a '
      'ShoppingItem with quantity 3, then the bar resets to 1', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(embedder: _NullEmbedder());
      list = (await services.listRepository.getAllOrdered()).first;
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Milk');
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-qty-inc')));
    await tester.tap(find.byKey(const Key('fm-add-item-bar-qty-inc')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
    await tester.pump();

    await settleRealIO(tester);

    final List<ShoppingItem> reloaded =
        (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    expect(reloaded.firstWhere((ShoppingItem i) => i.name == 'Milk').quantity, 3);

    final TextField nameField = tester.widget<TextField>(find.byKey(const Key('fm-add-item-bar-name')));
    expect(nameField.controller!.text, isEmpty);
    final TextField qtyField = tester.widget<TextField>(find.byKey(const Key('fm-add-item-bar-qty')));
    expect(qtyField.controller!.text, '1');

    // The add flow starts a 2-minute CategorisationTelemetryService observation-window timer
    // (spec 018) that's meant to outlive a single page in production; cancel it explicitly so
    // it isn't still pending when this test's binding tears down.
    services.categorisationTelemetryService.dispose();
  });

  // Separate test, not appended after the one above (which uses
  // settleRealIO — see test_support.dart's doc comment).
  testWidgets('adding an item without touching the quantity stepper '
      'defaults it to 1', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(embedder: _NullEmbedder());
      list = (await services.listRepository.getAllOrdered()).first;
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Eggs');
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
    await tester.pump();

    await settleRealIO(tester);

    final List<ShoppingItem> reloaded =
        (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    expect(reloaded.firstWhere((ShoppingItem i) => i.name == 'Eggs').quantity, 1);

    services.categorisationTelemetryService.dispose();
  });
}
