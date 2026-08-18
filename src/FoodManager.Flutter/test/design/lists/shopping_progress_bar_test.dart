import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return MaterialApp(theme: FmAppTheme.dark(), home: Scaffold(body: child));
}

void main() {
  group('FmShoppingProgressBar', () {
    testWidgets('renders a 3px track with a fill proportional to progress',
        (tester) async {
      await tester.pumpWidget(_wrap(const FmShoppingProgressBar(progress: 0.5)));

      final SizedBox sized = tester.widget<SizedBox>(find.byType(SizedBox).first);
      expect(sized.height, 3);

      final AnimatedFractionallySizedBox fill =
          tester.widget<AnimatedFractionallySizedBox>(
        find.byType(AnimatedFractionallySizedBox),
      );
      expect(fill.widthFactor, 0.5);
      expect(fill.duration, FmMotion.progressBar);
      expect(fill.curve, FmMotion.progressBarCurve);
    });

    testWidgets('clamps progress above 1.0 and below 0.0', (tester) async {
      await tester.pumpWidget(_wrap(const FmShoppingProgressBar(progress: 4.2)));
      AnimatedFractionallySizedBox fill = tester.widget(
        find.byType(AnimatedFractionallySizedBox),
      );
      expect(fill.widthFactor, 1.0);

      await tester.pumpWidget(_wrap(const FmShoppingProgressBar(progress: -1)));
      fill = tester.widget(find.byType(AnimatedFractionallySizedBox));
      expect(fill.widthFactor, 0.0);
    });

    testWidgets('fill uses the brand green, track uses surfaceCard',
        (tester) async {
      await tester.pumpWidget(_wrap(const FmShoppingProgressBar(progress: 0.3)));

      final Iterable<ColoredBox> boxes = tester.widgetList<ColoredBox>(
        find.byType(ColoredBox),
      );
      expect(boxes.map((b) => b.color), containsAll([_colors.surfaceCard, _colors.green]));
    });
  });
}
