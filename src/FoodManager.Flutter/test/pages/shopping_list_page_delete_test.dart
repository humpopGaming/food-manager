import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/theme.dart';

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
    await tester.pump(const Duration(milliseconds: 300)); // popup menu open animation
    await tester.tap(find.text('Delete list'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // dialog open animation

    // Confirmation shown, not yet deleted.
    expect(find.text('Delete this list?'), findsOneWidget);
    expect(popped, isFalse);

    // A11Y (WCAG 1.4.3): the dialog body uses textSecondary, not the 3.64:1 textMuted.
    final Text body = tester.widget(find.text('This list and all its items will be permanently removed.'));
    expect(body.style!.color, AppColors.textSecondary);

    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await settleRealIO(tester);

    final List<ShoppingList> remaining = await tester.runAsync(() => services.listRepository.getAllOrdered())
        as List<ShoppingList>;
    expect(remaining.any((ShoppingList l) => l.id == list.id), isFalse);
    expect(popped, isTrue);
    expect(poppedResult?.id, list.id);
  });
}
