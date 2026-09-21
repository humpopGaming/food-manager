import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('deleting a list shows a confirmation, then pops back carrying the deleted list', (tester) async {
    final AppServices services = AppServices();
    late final ShoppingList list;

    await tester.runAsync(() async {
      list = await services.listRepository.create('Hardware Store');
    });

    ShoppingList? poppedResult;
    bool popped = false;

    await pumpWithRealIO(
      tester,
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  poppedResult = await Navigator.of(context).push<ShoppingList?>(
                    MaterialPageRoute<ShoppingList?>(
                      builder: (_) => ShoppingListPage(services: services, list: list),
                    ),
                  );
                  popped = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await settleRealIO(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // list options sheet open animation
    await tester.tap(find.text('Delete List'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // sheet close + dialog open animation

    // Confirmation shown, not yet deleted (app redesign, spec 014: centered
    // card, not the old AlertDialog — see destructive_confirm_dialog.dart).
    expect(find.text('Delete "Hardware Store"?'), findsOneWidget);
    expect(
      find.text('Are you sure you want to delete this list? This action cannot be undone.'),
      findsOneWidget,
    );
    expect(popped, isFalse);

    await tester.tap(find.text('Yes, Delete List'));
    await settleRealIO(tester);

    final List<ShoppingList> remaining = await tester.runAsync(() => services.listRepository.getAllOrdered())
        as List<ShoppingList>;
    expect(remaining.any((ShoppingList l) => l.id == list.id), isFalse);
    expect(popped, isTrue);
    expect(poppedResult?.id, list.id);
  });
}
