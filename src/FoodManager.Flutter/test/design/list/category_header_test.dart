import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

// The design library exposes colors only via `FmColorScheme` (dark/light),
// not a standalone `FmColors` constant class — tests assert against the
// dark scheme's values directly since that's what's under test by default.
const FmColorScheme _colors = FmColorScheme.dark();

void main() {
  // STITCH-HANDOVER.md §2.3 (2026-09-15): the real Stitch markup keeps the
  // label in title case (no uppercasing) and has no bottom rule at all.
  testWidgets(
    'FmCategoryHeader keeps the label in title case and has no bottom rule',
    (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: FmCategoryHeader(label: 'Dairy'),
        ),
      );

      expect(find.text('Dairy'), findsOneWidget);
      expect(find.text('DAIRY'), findsNothing);
      expect(find.byType(DecoratedBox), findsNothing);
    },
  );

  testWidgets('count is omitted entirely when null', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: FmCategoryHeader(label: 'Dairy'),
      ),
    );

    expect(find.text('Dairy'), findsOneWidget);
    // Only the label Text should be present — no count Text sibling.
    expect(find.byType(Text), findsOneWidget);
  });

  testWidgets('shows the active-item count as an "N items" pill when provided',
      (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: FmCategoryHeader(label: 'Dairy', count: 4),
      ),
    );

    final Text countText = tester.widget<Text>(find.text('4 items'));
    expect(countText.style!.color, _colors.onSurfaceVariant);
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
    expect(find.text('12 items'), findsOneWidget);
  });

  // Bug #7 (2026-09-26 QA pass): Bakery and Dairy both resolved to 🧀,
  // visually indistinguishable in the category list / section headers.
  test('categoryIconFor: Bakery and Dairy resolve to different emoji', () {
    expect(categoryIconFor('Dairy'), '🧀');
    expect(categoryIconFor('Bakery'), isNot('🧀'));
    expect(categoryIconFor('Bakery'), '🍞');
  });
}
