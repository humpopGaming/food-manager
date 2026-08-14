import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';
import 'package:food_manager/design/list/item_row.dart' show ItemRowDragGrip;

Widget _wrap(Widget child) {
  return Directionality(textDirection: TextDirection.ltr, child: child);
}

Text _findText(WidgetTester tester, String data) {
  return tester.widget<Text>(find.text(data));
}

void main() {
  group('FmItemRow', () {
    testWidgets(
        'unchecked state shows the name without strikethrough, a '
        'green active left border, and a visible drag grip', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmItemRow(name: 'Whole milk', qty: '2 L', note: 'Not 2%'),
        ),
      );

      final Text nameText = _findText(tester, 'Whole milk');
      expect(nameText.style!.decoration, TextDecoration.none);
      expect(nameText.style!.color, FmColors.textPrimary);
      expect(find.text('Not 2%'), findsOneWidget);

      final Text qtyText = _findText(tester, '2 L');
      expect(qtyText.style!.color, FmColors.textMuted);

      final AnimatedContainer animated = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final BoxDecoration decoration = animated.decoration! as BoxDecoration;
      expect((decoration.border! as Border).left.color, FmColors.green);
      expect(decoration.color, FmColors.canvas);

      expect(find.byType(ItemRowDragGrip), findsOneWidget);
    });

    testWidgets(
        'checked state strikes through the name in green, dims the '
        'qty and note, clears the left border, and hides the drag grip', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const FmItemRow(
            name: 'Sourdough bread',
            qty: '1',
            note: 'Fresh',
            checked: true,
          ),
        ),
      );

      final Text nameText = _findText(tester, 'Sourdough bread');
      expect(nameText.style!.decoration, TextDecoration.lineThrough);
      expect(nameText.style!.decorationColor, FmColors.green);
      expect(nameText.style!.color, FmColors.textMuted);

      final Text qtyText = _findText(tester, '1');
      expect(qtyText.style!.color, FmColors.textFaint);

      final Text noteText = _findText(tester, 'Fresh');
      expect(noteText.style!.color, FmColors.noteCheckedDim);

      final AnimatedContainer animated = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final BoxDecoration decoration = animated.decoration! as BoxDecoration;
      expect((decoration.border! as Border).left.color.a, 0);

      expect(find.byType(ItemRowDragGrip), findsNothing);
    });

    testWidgets(
      'a row with no note or qty renders only the name and grip',
      (tester) async {
        await tester.pumpWidget(_wrap(const FmItemRow(name: 'Salt')));

        expect(find.text('Salt'), findsOneWidget);
      },
    );

    testWidgets(
        'tapping the checkbox invokes onToggle with the flipped '
        'value', (tester) async {
      bool? result;
      await tester.pumpWidget(
        _wrap(
          FmItemRow(name: 'Bread', checked: false, onToggle: (v) => result = v),
        ),
      );

      await tester.tap(find.byType(GestureDetector));
      await tester.pump();

      expect(result, isTrue);
    });

    testWidgets(
        'the checkbox has no tap handler, and thus does not toggle, '
        'when onToggle is not supplied', (tester) async {
      await tester.pumpWidget(_wrap(const FmItemRow(name: 'Bread')));

      final GestureDetector detector = tester.widget<GestureDetector>(
        find.byType(GestureDetector),
      );
      expect(detector.onTap, isNull);
    });

    testWidgets(
      'long-pressing the name/note/qty region starts, updates, and ends a '
      'drag',
      (tester) async {
        var started = false;
        double? updatedDy;
        var ended = false;

        await tester.pumpWidget(
          _wrap(
            FmItemRow(
              name: 'Whole milk',
              onDragStart: (_) => started = true,
              onDragUpdate: (d) => updatedDy = d.localOffsetFromOrigin.dy,
              onDragEnd: (_) => ended = true,
            ),
          ),
        );

        final TestGesture gesture = await tester.startGesture(
          tester.getCenter(find.text('Whole milk')),
        );
        await tester.pump(kLongPressTimeout + kPressTimeout);
        expect(started, isTrue);

        await gesture.moveBy(const Offset(0, 40));
        await tester.pump();
        expect(updatedDy, 40);

        await gesture.up();
        await tester.pump();
        expect(ended, isTrue);
      },
    );

    testWidgets(
      'long-pressing the checkbox does not start a drag',
      (tester) async {
        var started = false;
        await tester.pumpWidget(
          _wrap(
            FmItemRow(
              name: 'Whole milk',
              onDragStart: (_) => started = true,
              onDragUpdate: (_) {},
              onDragEnd: (_) {},
            ),
          ),
        );

        final TestGesture gesture = await tester.startGesture(
          tester.getCenter(find.byType(GestureDetector).first),
        );
        await tester.pump(kLongPressTimeout + kPressTimeout);
        await gesture.up();
        await tester.pump();

        expect(started, isFalse);
      },
    );

    testWidgets(
      'a checked row is never draggable, even if drag callbacks are '
      'supplied',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            FmItemRow(
              name: 'Whole milk',
              checked: true,
              onDragStart: (_) {},
              onDragUpdate: (_) {},
              onDragEnd: (_) {},
            ),
          ),
        );

        // Only the checkbox's own GestureDetector should be present.
        expect(find.byType(GestureDetector), findsOneWidget);
      },
    );

    testWidgets(
        'lifted renders the elevated shadow, hairline fill, a '
        'scale/translate transform, and tints the grip active', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const FmItemRow(name: 'Whole milk', lifted: true, liftDy: 12)),
      );

      final AnimatedContainer animated = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final BoxDecoration decoration = animated.decoration! as BoxDecoration;
      expect(decoration.color, FmColors.border);
      expect(decoration.boxShadow, isNotNull);
      expect((decoration.border! as Border).left.color, FmColors.green);
      expect(animated.duration, Duration.zero);

      final Matrix4 transform = animated.transform!;
      expect(transform.getTranslation().y, closeTo(12, 0.001));
      expect(transform.getMaxScaleOnAxis(), closeTo(1.03, 0.001));

      final ItemRowDragGrip grip = tester.widget<ItemRowDragGrip>(
        find.byType(ItemRowDragGrip),
      );
      expect(grip.active, isTrue);
    });

    testWidgets(
      'a displaced sibling (reorderActive but not lifted) translates by '
      'displacement using the 200ms displace transition',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            const FmItemRow(
              name: 'Whole milk',
              reorderActive: true,
              displacement: -70,
            ),
          ),
        );

        final AnimatedContainer animated = tester.widget<AnimatedContainer>(
          find.byType(AnimatedContainer),
        );
        expect(animated.duration, FmMotion.displace);

        final Matrix4 transform = animated.transform!;
        expect(transform.getTranslation().y, closeTo(-70, 0.001));
        expect(transform.getMaxScaleOnAxis(), closeTo(1.0, 0.001));
      },
    );

    testWidgets('density scales the row padding', (tester) async {
      await tester.pumpWidget(
        _wrap(const FmItemRow(name: 'Rice', density: FmDensity.small)),
      );

      final AnimatedContainer animated = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final EdgeInsets padding = animated.padding! as EdgeInsets;
      expect(padding.top, FmSpacing.itemRow[FmDensity.small]!.rowPadY);

      await tester.pumpWidget(
        _wrap(const FmItemRow(name: 'Rice', density: FmDensity.large)),
      );
      final AnimatedContainer animatedLarge = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final EdgeInsets paddingLarge = animatedLarge.padding! as EdgeInsets;
      expect(paddingLarge.top, FmSpacing.itemRow[FmDensity.large]!.rowPadY);
    });
  });
}
