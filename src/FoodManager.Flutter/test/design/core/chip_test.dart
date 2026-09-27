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

    // STITCH-HANDOVER.md §2.2 (2026-09-15): unselected chips use a subtle
    // drop shadow, not a border — the real Stitch markup has no border class
    // at all on the unselected state.
    testWidgets('unselected: surfaceContainerLowest background, textMuted '
        'label, subtle shadow instead of a border — dark theme', (tester) async {
      await tester.pumpWidget(
        _wrap(FmChip(label: 'L', onTap: () {}, selected: false)),
      );

      final FmColorScheme colors = FmColorScheme.dark();
      final Container container = tester.widget<Container>(find.byType(Container));
      final BoxDecoration decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, colors.surfaceContainerLowest);
      expect(decoration.border, isNull);
      expect(decoration.boxShadow, isNotNull);

      final Text text = tester.widget<Text>(find.text('L'));
      expect(text.style!.color, colors.textMuted);
    });

    testWidgets('selected: green background, no shadow, textOnAccent label — '
        'dark theme', (tester) async {
      await tester.pumpWidget(
        _wrap(FmChip(label: 'L', onTap: () {}, selected: true)),
      );

      final FmColorScheme colors = FmColorScheme.dark();
      final Container container = tester.widget<Container>(find.byType(Container));
      final BoxDecoration decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, colors.greenFill);
      expect(decoration.boxShadow, isNull);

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

    // Bug #12 (2026-09-26 QA pass): category/list filter chips measured
    // 24-36dp tall on a real device, under Android's 48dp minimum tap
    // target. The visible pill itself must stay small (its own callers'
    // rows are deliberately compact) — only the tappable area grows.
    testWidgets('the tappable area is at least 48dp tall even when the '
        'surrounding row gives it more room', (tester) async {
      await tester.pumpWidget(
        _wrap(
          SizedBox(height: 48, child: FmChip(label: 'kg', onTap: () {})),
        ),
      );

      final Size gestureSize = tester.getSize(find.byType(GestureDetector));
      expect(gestureSize.height, greaterThanOrEqualTo(48));

      // The visible pill itself is unchanged (still FmSpacing.chipHeight),
      // just centered within the taller tap area.
      final Size pillSize = tester.getSize(find.byType(Container));
      expect(pillSize.height, FmSpacing.chipHeight);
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
