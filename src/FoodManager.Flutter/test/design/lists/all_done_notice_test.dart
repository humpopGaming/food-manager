import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return MaterialApp(theme: FmAppTheme.dark(), home: Scaffold(body: child));
}

void main() {
  group('FmAllDoneNotice', () {
    testWidgets(
        "shows 'Everything's grabbed.' — distinct from "
        "FmShoppingEmptyState's 'Nothing to grab.'", (tester) async {
      await tester.pumpWidget(_wrap(const FmAllDoneNotice()));

      expect(find.text("Everything's grabbed."), findsOneWidget);
      expect(find.textContaining('Nothing to grab'), findsNothing);
    });

    testWidgets('uses muted text at 14px, not a strikethrough/hero style',
        (tester) async {
      await tester.pumpWidget(_wrap(const FmAllDoneNotice()));

      final Text text = tester.widget<Text>(find.text("Everything's grabbed."));
      expect(text.style!.color, _colors.textMuted);
      expect(text.style!.fontSize, 14);
      expect(text.style!.decoration, isNull);
    });
  });
}
