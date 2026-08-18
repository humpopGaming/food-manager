import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Widget _wrap(WidgetBuilder sheetBuilder) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(
      body: Builder(
        builder: (BuildContext context) => Center(
          child: ElevatedButton(
            onPressed: () => showFmBottomSheet<void>(context, builder: sheetBuilder),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('FmBottomSheet', () {
    testWidgets('renders its child content', (tester) async {
      await tester.pumpWidget(
        _wrap((_) => const FmBottomSheet(child: Text('sheet content'))),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('sheet content'), findsOneWidget);
    });

    testWidgets('shows no Done row when onDone is null', (tester) async {
      await tester.pumpWidget(
        _wrap((_) => const FmBottomSheet(child: Text('sheet content'))),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-bottom-sheet-done')), findsNothing);
    });

    testWidgets('shows a Done row and invokes onDone when tapped',
        (tester) async {
      var doneCount = 0;
      await tester.pumpWidget(
        _wrap(
          (_) => FmBottomSheet(
            onDone: () => doneCount++,
            child: const Text('sheet content'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-bottom-sheet-done')), findsOneWidget);
      await tester.tap(find.byKey(const Key('fm-bottom-sheet-done')));
      await tester.pump();

      expect(doneCount, 1);
    });

    testWidgets(
        'dragging the handle past the dismiss threshold closes the sheet',
        (tester) async {
      await tester.pumpWidget(
        _wrap((_) => const FmBottomSheet(child: Text('sheet content'))),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('sheet content'), findsOneWidget);

      await tester.drag(
        find.byKey(const Key('fm-bottom-sheet-handle')),
        const Offset(0, 120),
      );
      await tester.pumpAndSettle();

      expect(find.text('sheet content'), findsNothing);
    });

    testWidgets(
        'dragging the handle short of the dismiss threshold snaps back '
        'and keeps the sheet open', (tester) async {
      await tester.pumpWidget(
        _wrap((_) => const FmBottomSheet(child: Text('sheet content'))),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.drag(
        find.byKey(const Key('fm-bottom-sheet-handle')),
        const Offset(0, 30),
      );
      await tester.pumpAndSettle();

      expect(find.text('sheet content'), findsOneWidget);
    });

    testWidgets('tapping the backdrop dismisses the sheet', (tester) async {
      await tester.pumpWidget(
        _wrap((_) => const FmBottomSheet(child: Text('sheet content'))),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Tap far above the sheet, on the modal barrier.
      await tester.tapAt(const Offset(200, 50));
      await tester.pumpAndSettle();

      expect(find.text('sheet content'), findsNothing);
    });
  });
}
