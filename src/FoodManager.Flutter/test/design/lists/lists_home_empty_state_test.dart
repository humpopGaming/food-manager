import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(body: child),
  );
}

void main() {
  group('FmListsHomeEmptyState', () {
    testWidgets(
        'shows the Lists Home empty-state copy — not the shopping-list '
        "screen's unrelated 'Nothing to grab.' copy", (tester) async {
      await tester.pumpWidget(_wrap(const FmListsHomeEmptyState()));

      expect(find.text('No lists yet'), findsOneWidget);
      expect(
        find.text('Add your first shopping list below.'),
        findsOneWidget,
      );
      expect(find.textContaining('Nothing to grab'), findsNothing);
    });

    testWidgets('title has no strikethrough/underline decoration',
        (tester) async {
      await tester.pumpWidget(_wrap(const FmListsHomeEmptyState()));

      final Text title = tester.widget<Text>(find.text('No lists yet'));
      expect(title.style!.decoration, isNull);
      expect(title.style!.fontSize, 26);
      expect(title.style!.color, _colors.textHi);
    });

    testWidgets('subtitle uses the muted text color', (tester) async {
      await tester.pumpWidget(_wrap(const FmListsHomeEmptyState()));

      final Text subtitle = tester.widget<Text>(
        find.text('Add your first shopping list below.'),
      );
      expect(subtitle.style!.color, _colors.textMuted);
      expect(subtitle.style!.fontSize, 14);
    });
  });
}
