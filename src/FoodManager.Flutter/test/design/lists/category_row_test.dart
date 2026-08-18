import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';
import 'package:food_manager/design/list/item_row.dart' show ItemRowDragGrip;

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(
      body: ReorderableListView(
        onReorderItem: (_, __) {},
        children: <Widget>[
          KeyedSubtree(key: const ValueKey<String>('row'), child: child),
        ],
      ),
    ),
  );
}

BoxDecoration _fgDecoration(WidgetTester tester) {
  final Container fg =
      tester.widget<Container>(find.byKey(const Key('fm-category-row-fg')));
  return fg.decoration! as BoxDecoration;
}

void main() {
  group('FmCategoryRow', () {
    testWidgets('unlocked idle: green left border, canvas background, grip',
        (tester) async {
      await tester.pumpWidget(_wrap(const FmCategoryRow(index: 0, name: 'Dairy')));

      expect(find.text('DAIRY'), findsOneWidget);
      final BoxDecoration deco = _fgDecoration(tester);
      expect(deco.color, _colors.canvas);
      expect((deco.border! as Border).left.color, _colors.green);
      expect(find.byType(ItemRowDragGrip), findsOneWidget);
      expect(find.byKey(const Key('fm-category-row-locked-badge')), findsNothing);
    });

    testWidgets(
        'locked: muted left border, canvasAlt background, badge instead '
        'of grip, faint uppercase name', (tester) async {
      await tester.pumpWidget(
        _wrap(const FmCategoryRow(index: 0, name: 'Uncategorised', locked: true)),
      );

      expect(find.text('UNCATEGORISED'), findsOneWidget);
      final BoxDecoration deco = _fgDecoration(tester);
      expect(deco.color, _colors.canvasAlt);
      expect((deco.border! as Border).left.color, _colors.border);
      expect(find.byType(ItemRowDragGrip), findsNothing);
      expect(find.byKey(const Key('fm-category-row-locked-badge')), findsOneWidget);
      expect(find.text('LOCKED'), findsOneWidget);

      final Text nameText = tester.widget<Text>(find.text('UNCATEGORISED'));
      expect(nameText.style!.color, _colors.textFaint);
    });

    testWidgets('dragging: border-colored background, green-tinted grip',
        (tester) async {
      await tester.pumpWidget(
        _wrap(const FmCategoryRow(index: 0, name: 'Dairy', dragging: true)),
      );

      final BoxDecoration deco = _fgDecoration(tester);
      expect(deco.color, _colors.border);
      final ItemRowDragGrip grip =
          tester.widget<ItemRowDragGrip>(find.byType(ItemRowDragGrip));
      expect(grip.active, isTrue);
    });

    testWidgets('truncates a long name to a single line with ellipsis',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmCategoryRow(
            index: 0,
            name: 'A genuinely enormous category name that would never fit '
                'on one line of a phone screen',
          ),
        ),
      );

      final Text text = tester.widget<Text>(find.textContaining('ENORMOUS'));
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
    });

    testWidgets('a single tap does nothing (no onDoubleTap side effect)',
        (tester) async {
      var doubleTapped = false;
      await tester.pumpWidget(
        _wrap(
          FmCategoryRow(
            index: 0,
            name: 'Dairy',
            onDoubleTap: () => doubleTapped = true,
          ),
        ),
      );

      await tester.tap(find.text('DAIRY'));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));

      expect(doubleTapped, isFalse);
    });

    testWidgets('two quick taps invoke onDoubleTap', (tester) async {
      var doubleTapped = false;
      await tester.pumpWidget(
        _wrap(
          FmCategoryRow(
            index: 0,
            name: 'Dairy',
            onDoubleTap: () => doubleTapped = true,
          ),
        ),
      );

      await tester.tap(find.text('DAIRY'));
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.text('DAIRY'));
      await tester.pumpAndSettle();

      expect(doubleTapped, isTrue);
    });

    testWidgets('locked row ignores double-tap (no rename)', (tester) async {
      var doubleTapped = false;
      await tester.pumpWidget(
        _wrap(
          FmCategoryRow(
            index: 0,
            name: 'Uncategorised',
            locked: true,
            onDoubleTap: () => doubleTapped = true,
          ),
        ),
      );

      await tester.tap(find.text('UNCATEGORISED'));
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.text('UNCATEGORISED'));
      await tester.pumpAndSettle();

      expect(doubleTapped, isFalse);
    });

    testWidgets(
        'swipe left past the -95 threshold animates out and invokes '
        'onSwipeDelete after the 190ms exit animation', (tester) async {
      var deleted = false;
      await tester.pumpWidget(
        _wrap(
          FmCategoryRow(
            index: 0,
            name: 'Dairy',
            onSwipeDelete: () => deleted = true,
          ),
        ),
      );

      await tester.drag(find.text('DAIRY'), const Offset(-140, 0));
      await tester.pump();
      expect(deleted, isFalse);

      // Exit animation is 190ms; not yet complete just after release.
      await tester.pump(const Duration(milliseconds: 100));
      expect(deleted, isFalse);

      await tester.pump(const Duration(milliseconds: 150));
      expect(deleted, isTrue);
    });

    testWidgets('swipe left under the threshold snaps back without deleting',
        (tester) async {
      var deleted = false;
      await tester.pumpWidget(
        _wrap(
          FmCategoryRow(
            index: 0,
            name: 'Dairy',
            onSwipeDelete: () => deleted = true,
          ),
        ),
      );

      await tester.drag(find.text('DAIRY'), const Offset(-40, 0));
      await tester.pumpAndSettle();

      expect(deleted, isFalse);
    });

    testWidgets('swiping right is a no-op (one-directional swipe only)',
        (tester) async {
      var deleted = false;
      await tester.pumpWidget(
        _wrap(
          FmCategoryRow(
            index: 0,
            name: 'Dairy',
            onSwipeDelete: () => deleted = true,
          ),
        ),
      );

      await tester.drag(find.text('DAIRY'), const Offset(140, 0));
      await tester.pumpAndSettle();

      expect(deleted, isFalse);
      expect(find.byKey(const Key('fm-category-row-delete-reveal')), findsWidgets);
    });

    testWidgets('locked row has no swipe gesture (onSwipeDelete never wired)',
        (tester) async {
      var deleted = false;
      await tester.pumpWidget(
        _wrap(
          FmCategoryRow(
            index: 0,
            name: 'Uncategorised',
            locked: true,
            onSwipeDelete: () => deleted = true,
          ),
        ),
      );

      await tester.drag(find.text('UNCATEGORISED'), const Offset(-140, 0));
      await tester.pumpAndSettle();

      expect(deleted, isFalse);
      expect(find.byKey(const Key('fm-category-row-delete-reveal')), findsNothing);
    });

    testWidgets(
        'renders without overflow at a realistic 360dp phone width with a '
        'long name', (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          const FmCategoryRow(
            index: 0,
            name: 'A genuinely enormous category name that would never fit '
                'on one line of a phone screen',
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'renders without overflow at a realistic 360dp phone width, locked',
        (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          const FmCategoryRow(
            index: 0,
            name: 'A genuinely enormous locked category name overflow test',
            locked: true,
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });
}
