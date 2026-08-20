import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return MaterialApp(theme: FmAppTheme.dark(), home: Scaffold(body: child));
}

void main() {
  group('FmCheckedSectionHeader', () {
    testWidgets('collapsed shows the count and "Show checked items"',
        (tester) async {
      await tester.pumpWidget(
        _wrap(FmCheckedSectionHeader(count: 3, expanded: false, onTap: () {})),
      );

      expect(find.text('(3) Show checked items'), findsOneWidget);
    });

    testWidgets('expanded shows "Hide checked items" and rotates the chevron',
        (tester) async {
      await tester.pumpWidget(
        _wrap(FmCheckedSectionHeader(count: 3, expanded: true, onTap: () {})),
      );

      expect(find.text('(3) Hide checked items'), findsOneWidget);
      final AnimatedRotation rotation =
          tester.widget<AnimatedRotation>(find.byType(AnimatedRotation));
      expect(rotation.turns, 0.5);
      expect(rotation.duration, FmMotion.checkedChevron);
    });

    testWidgets('tapping invokes onTap', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          FmCheckedSectionHeader(
            count: 1,
            expanded: false,
            onTap: () => tapped = true,
          ),
        ),
      );

      await tester.tap(find.byType(GestureDetector));
      expect(tapped, isTrue);
    });

    testWidgets('a long realistic count still lays out at narrow widths',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 360,
            child: FmCheckedSectionHeader(count: 128, expanded: true, onTap: () {}),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('FmAutoDeleteNotice', () {
    testWidgets('shows the exact auto-delete copy in faint text',
        (tester) async {
      await tester.pumpWidget(_wrap(const FmAutoDeleteNotice()));

      final Text text = tester.widget<Text>(
        find.text('All checked items are auto deleted'),
      );
      expect(text.style!.color, _colors.textFaint);
      expect(text.style!.fontSize, 12);
    });
  });
}
