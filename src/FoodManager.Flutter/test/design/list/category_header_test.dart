import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

// The design library exposes colors only via `FmColorScheme` (dark/light),
// not a standalone `FmColors` constant class — tests assert against the
// dark scheme's values directly since that's what's under test by default.
const FmColorScheme _colors = FmColorScheme.dark();

void main() {
  testWidgets(
    'FmCategoryHeader uppercases the label and shows a green bottom rule',
    (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: FmCategoryHeader(label: 'Dairy'),
        ),
      );

      expect(find.text('DAIRY'), findsOneWidget);
      expect(find.text('Dairy'), findsNothing);

      final DecoratedBox box = tester.widget<DecoratedBox>(
        find.byType(DecoratedBox).first,
      );
      final BoxDecoration decoration = box.decoration as BoxDecoration;
      expect(decoration.color, _colors.canvas);
      final Border border = decoration.border! as Border;
      expect(border.bottom.color, _colors.green);
      expect(border.bottom.width, FmBorderWidth.active);
    },
  );

  testWidgets('count is omitted entirely when null', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: FmCategoryHeader(label: 'Dairy'),
      ),
    );

    expect(find.text('DAIRY'), findsOneWidget);
    // Only the label Text should be present — no count Text sibling.
    expect(find.byType(Text), findsOneWidget);
  });

  testWidgets('shows the active-item count in yellow mono when provided',
      (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: FmCategoryHeader(label: 'Dairy', count: 4),
      ),
    );

    final Text countText = tester.widget<Text>(find.text('4'));
    expect(countText.style!.color, _colors.yellow);
    expect(countText.style!.fontFamily, FmTypography.numberFontFamily);
  });

  testWidgets(
      'a long category name still lays out at a narrow 360dp width without '
      'overflow, ellipsizing rather than pushing the count off-screen',
      (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 360,
          child: FmCategoryHeader(
            label: 'A Truly Extraordinarily Long Category Name For Testing',
            count: 12,
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('12'), findsOneWidget);
  });
}
