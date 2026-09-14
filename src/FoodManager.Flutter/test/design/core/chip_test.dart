import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Widget _wrap(Widget child, {ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? FmAppTheme.dark(),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('FmChip', () {
    testWidgets('renders its label and calls onTap when tapped',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(FmChip(label: 'kg', onTap: () => tapped = true)),
      );

      expect(find.text('kg'), findsOneWidget);
      await tester.tap(find.text('kg'));
      expect(tapped, isTrue);
    });

    testWidgets('unselected: transparent background, textMuted label, '
        'colors.border outline — dark theme', (tester) async {
      await tester.pumpWidget(
        _wrap(FmChip(label: 'L', onTap: () {}, selected: false)),
      );

      final FmColorScheme colors = FmColorScheme.dark();
      final Container container = tester.widget<Container>(find.byType(Container));
      final BoxDecoration decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, Colors.transparent);
      expect((decoration.border as Border).top.color, colors.border);

      final Text text = tester.widget<Text>(find.text('L'));
      expect(text.style!.color, colors.textMuted);
    });

    testWidgets('selected: green background/border, textOnAccent label — '
        'dark theme', (tester) async {
      await tester.pumpWidget(
        _wrap(FmChip(label: 'L', onTap: () {}, selected: true)),
      );

      final FmColorScheme colors = FmColorScheme.dark();
      final Container container = tester.widget<Container>(find.byType(Container));
      final BoxDecoration decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, colors.greenFill);
      expect((decoration.border as Border).top.color, colors.greenFill);

      final Text text = tester.widget<Text>(find.text('L'));
      expect(text.style!.color, colors.textOnAccent);
    });

    testWidgets(
        'selected: textOnAccent label color clears WCAG AA small-text '
        'contrast (4.5:1) against green in BOTH themes', (tester) async {
      // Regression test (2026-08-15 critic finding): the label previously
      // used `checkGlyph`, which is correctly tuned for icon-scale content
      // (only needs 3:1) but measured ~3.97:1 as small text against
      // light-theme green — below the 4.5:1 WCAG AA bar for 11px/w600
      // text. A luminance-difference proxy check missed this the first
      // time; assert the real WCAG contrast ratio instead.
      for (final FmColorScheme colors in [
        FmColorScheme.dark(),
        FmColorScheme.light(),
      ]) {
        expect(_contrastRatio(colors.textOnAccent, colors.greenFill),
            greaterThanOrEqualTo(4.5));
      }

      await tester.pumpWidget(
        _wrap(
          FmChip(label: 'L', onTap: () {}, selected: true),
          theme: FmAppTheme.light(),
        ),
      );
      final FmColorScheme light = FmColorScheme.light();
      final Text text = tester.widget<Text>(find.text('L'));
      expect(text.style!.color, light.textOnAccent);
    });
  });
}

/// WCAG 2.x relative-luminance contrast ratio, (L1+0.05)/(L2+0.05) with
/// L1 the lighter of the two.
double _contrastRatio(Color a, Color b) {
  final double la = a.computeLuminance();
  final double lb = b.computeLuminance();
  final double lighter = la > lb ? la : lb;
  final double darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}
