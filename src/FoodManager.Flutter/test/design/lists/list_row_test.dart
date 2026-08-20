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

void main() {
  group('FmListRow', () {
    testWidgets('shows the name and "d/t items" progress when non-empty',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            index: 0,
            name: 'Whole foods',
            itemCount: 5,
            checkedCount: 2,
          ),
        ),
      );

      expect(find.text('Whole foods'), findsOneWidget);
      expect(find.text('2/5 items'), findsOneWidget);
    });

    testWidgets('shows "Empty" progress when itemCount is 0',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            index: 0,
            name: 'New list',
            itemCount: 0,
            checkedCount: 0,
          ),
        ),
      );

      expect(find.text('Empty'), findsOneWidget);
    });

    testWidgets('shows no badge by default', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            index: 0,
            name: 'Private list',
            itemCount: 1,
            checkedCount: 0,
          ),
        ),
      );

      expect(find.byKey(const Key('fm-list-row-owner-badge')), findsNothing);
      expect(find.byKey(const Key('fm-list-row-shared-badge')), findsNothing);
    });

    testWidgets(
        'shows the (non-interactive) owner badge when badge is '
        'ownedByOther', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            index: 0,
            name: 'Roommate\'s groceries',
            itemCount: 1,
            checkedCount: 0,
            badge: FmListRowBadge.ownedByOther,
            onBadgeTap: () => tapped = true,
          ),
        ),
      );

      expect(find.byKey(const Key('fm-list-row-owner-badge')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-row-shared-badge')), findsNothing);

      // Non-interactive: tapping it must not invoke onBadgeTap.
      await tester.tap(find.byKey(const Key('fm-list-row-owner-badge')));
      await tester.pump();
      expect(tapped, isFalse);
    });

    testWidgets(
        'shows the shared badge when badge is shared, and invokes '
        'onBadgeTap when tapped', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            index: 0,
            name: 'Whole foods',
            itemCount: 1,
            checkedCount: 0,
            badge: FmListRowBadge.shared,
            onBadgeTap: () => tapped = true,
          ),
        ),
      );

      expect(find.byKey(const Key('fm-list-row-shared-badge')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-row-owner-badge')), findsNothing);

      await tester.tap(find.byKey(const Key('fm-list-row-shared-badge')));
      await tester.pump();
      expect(tapped, isTrue);
    });

    testWidgets('invokes onTap on a single tap', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            index: 0,
            name: 'Whole foods',
            itemCount: 1,
            checkedCount: 0,
            onTap: () => tapped = true,
          ),
        ),
      );

      await tester.tap(find.text('Whole foods'));
      // Wait past the double-tap disambiguation window without a second
      // tap, so the gesture arena resolves it as a single tap.
      await tester.pumpAndSettle(const Duration(milliseconds: 400));

      expect(tapped, isTrue);
    });

    testWidgets(
        'invokes onDoubleTap (not onTap) when tapped twice quickly',
        (tester) async {
      var tapped = false;
      var doubleTapped = false;
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            index: 0,
            name: 'Whole foods',
            itemCount: 1,
            checkedCount: 0,
            onTap: () => tapped = true,
            onDoubleTap: () => doubleTapped = true,
          ),
        ),
      );

      await tester.tap(find.text('Whole foods'));
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.text('Whole foods'));
      await tester.pumpAndSettle();

      expect(doubleTapped, isTrue);
      expect(tapped, isFalse);
    });

    testWidgets(
        'while dragging, tints the background border color and the grip '
        'green; otherwise the grip is textDisabled-colored', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            index: 0,
            name: 'Whole foods',
            itemCount: 1,
            checkedCount: 0,
          ),
        ),
      );
      Material material = tester.widget<Material>(
        find.descendant(
          of: find.byType(FmListRow),
          matching: find.byType(Material),
        ).first,
      );
      expect(material.color, _colors.surfaceCard);

      ItemRowDragGrip grip =
          tester.widget<ItemRowDragGrip>(find.byType(ItemRowDragGrip));
      expect(grip.active, isFalse);

      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            index: 0,
            name: 'Whole foods',
            itemCount: 1,
            checkedCount: 0,
            dragging: true,
          ),
        ),
      );
      material = tester.widget<Material>(
        find.descendant(
          of: find.byType(FmListRow),
          matching: find.byType(Material),
        ).first,
      );
      expect(material.color, _colors.border);

      grip = tester.widget<ItemRowDragGrip>(find.byType(ItemRowDragGrip));
      expect(grip.active, isTrue);
    });

    testWidgets('always shows a drag grip (lists have no "checked" state)',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            index: 0,
            name: 'Whole foods',
            itemCount: 1,
            checkedCount: 0,
          ),
        ),
      );

      expect(find.byType(ItemRowDragGrip), findsOneWidget);
    });

    testWidgets('truncates a long name to a single line with ellipsis',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            index: 0,
            name: 'A shopping list with a genuinely enormous name that '
                'would never fit on one line of a phone screen',
            itemCount: 0,
            checkedCount: 0,
          ),
        ),
      );

      final Text text = tester.widget<Text>(find.textContaining('A shopping list'));
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
    });
  });
}
