import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Widget _wrap(Widget child) {
  return MaterialApp(theme: FmAppTheme.light(), home: Scaffold(body: child));
}

void main() {
  group('FmShoppingEmptyState', () {
    testWidgets("shows Stitch's empty-state copy, distinct from Lists Home", (tester) async {
      await tester.pumpWidget(_wrap(FmShoppingEmptyState(onAddStaple: (_) {})));

      expect(find.text('Your shopping list is empty'), findsOneWidget);
      expect(find.textContaining('Add your weekly groceries'), findsOneWidget);
      expect(find.text('No lists yet'), findsNothing);
      // Tips come from the one-line tip at the top of the list now, not a box here.
      expect(find.textContaining('voice restock with Alexa'), findsNothing);
    });

    testWidgets('offers the quick-add staples and reports the tapped one', (tester) async {
      final List<String> added = <String>[];
      await tester.pumpWidget(_wrap(FmShoppingEmptyState(onAddStaple: added.add)));

      expect(find.text('QUICK ADD STAPLES'), findsOneWidget);
      for (final String staple in FmShoppingEmptyState.staples) {
        expect(find.text(staple), findsOneWidget);
      }

      await tester.tap(find.text('Whole Milk'));
      expect(added, <String>['Whole Milk']);
    });

    testWidgets('scrolls rather than overflowing on a short viewport', (tester) async {
      tester.view.physicalSize = const Size(320, 320);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_wrap(FmShoppingEmptyState(onAddStaple: (_) {})));

      expect(tester.takeException(), isNull);
    });
  });
}
