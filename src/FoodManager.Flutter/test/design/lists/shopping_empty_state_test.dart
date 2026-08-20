import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return MaterialApp(theme: FmAppTheme.dark(), home: Scaffold(body: child));
}

void main() {
  group('FmShoppingEmptyState', () {
    testWidgets(
        "shows the shopping-list screen's own copy, distinct from Lists "
        "Home's 'No lists yet'", (tester) async {
      await tester.pumpWidget(_wrap(const FmShoppingEmptyState()));

      expect(find.textContaining('Nothing to grab'), findsOneWidget);
      expect(find.text('No lists yet'), findsNothing);
    });

    testWidgets('title is white, 40px, bold', (tester) async {
      await tester.pumpWidget(_wrap(const FmShoppingEmptyState()));

      final RichText rich = tester.widget<RichText>(find.byType(RichText));
      // `Text.rich` wraps the supplied span in its own ambient-styled
      // parent span — the actual title style is the (only) child span.
      final TextSpan outer = rich.text as TextSpan;
      final TextSpan root = outer.children!.single as TextSpan;
      expect(root.style!.fontSize, 40);
      expect(root.style!.fontWeight, FontWeight.w700);
      expect(root.style!.color, _colors.textHi);
    });

    testWidgets('centers within the available space', (tester) async {
      await tester.pumpWidget(_wrap(const FmShoppingEmptyState()));
      expect(find.byType(Center), findsWidgets);
    });
  });
}
