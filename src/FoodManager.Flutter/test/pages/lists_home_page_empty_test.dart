import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('deleting the last remaining list shows the zero-lists empty state, with undo available', (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    expect(find.text('My List'), findsOneWidget);

    await tester.tap(find.text('My List'));
    await settleRealIO(tester);
    await tester.tap(find.byType(PopupMenuButton<int>));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Delete list'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('fm-confirm-dialog-confirm')));
    await settleRealIO(tester);

    final Iterable<String> richTextContents =
        find.byType(RichText).evaluate().map((Element e) => (e.widget as RichText).text.toPlainText());
    expect(richTextContents, contains(contains('No lists yet')));
    expect(find.text('"My List" deleted'), findsOneWidget);

    final List<ShoppingList> remaining = await tester.runAsync(() => services.listRepository.getAllOrdered())
        as List<ShoppingList>;
    expect(remaining, isEmpty);

    // "Add a list" control remains present and usable (FR-007).
    expect(find.byType(TextField), findsOneWidget);
  });
}
