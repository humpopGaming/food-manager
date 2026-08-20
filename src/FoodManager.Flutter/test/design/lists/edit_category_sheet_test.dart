import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Future<void> _open(
  WidgetTester tester, {
  required String currentName,
  ValueChanged<String>? onDone,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: FmAppTheme.dark(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: ElevatedButton(
              onPressed: () => showFmBottomSheet<void>(
                context,
                builder: (_) => FmEditCategorySheet(
                  currentName: currentName,
                  onDone: onDone ?? (String name) {},
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('FmEditCategorySheet — anatomy', () {
    testWidgets('renders pre-filled with the current name, no autofocus',
        (tester) async {
      await _open(tester, currentName: 'Dairy');

      final TextField field = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-category-name-field')),
      );
      expect(field.controller!.text, 'Dairy');
      expect(field.autofocus, isFalse);
    });

    testWidgets('shows the shared sheet handle and Done link', (tester) async {
      await _open(tester, currentName: 'Dairy');

      expect(find.byKey(const Key('fm-bottom-sheet-handle')), findsOneWidget);
      expect(find.byKey(const Key('fm-bottom-sheet-done')), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
    });
  });

  group('FmEditCategorySheet — Done commits', () {
    testWidgets('Done trims the field and commits the trimmed name',
        (tester) async {
      String? committed;
      await _open(
        tester,
        currentName: 'Dairy',
        onDone: (String name) => committed = name,
      );

      await tester.enterText(
        find.byKey(const Key('fm-edit-category-name-field')),
        '  Bakery  ',
      );
      await tester.tap(find.byKey(const Key('fm-bottom-sheet-done')));
      await tester.pumpAndSettle();

      expect(committed, 'Bakery');
      expect(find.byKey(const Key('fm-edit-category-sheet')), findsNothing);
    });

    testWidgets(
        'Done on an empty/whitespace-only field does not invoke onDone '
        '(matches the prototype\'s silent no-op) but still closes the sheet',
        (tester) async {
      var doneCalled = false;
      await _open(
        tester,
        currentName: 'Dairy',
        onDone: (String name) => doneCalled = true,
      );

      await tester.enterText(
        find.byKey(const Key('fm-edit-category-name-field')),
        '   ',
      );
      await tester.tap(find.byKey(const Key('fm-bottom-sheet-done')));
      await tester.pumpAndSettle();

      expect(doneCalled, isFalse);
      expect(find.byKey(const Key('fm-edit-category-sheet')), findsNothing);
    });

    testWidgets('submitting via the keyboard action also commits',
        (tester) async {
      String? committed;
      await _open(
        tester,
        currentName: 'Dairy',
        onDone: (String name) => committed = name,
      );

      await tester.enterText(
        find.byKey(const Key('fm-edit-category-name-field')),
        'Produce',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(committed, 'Produce');
    });
  });

  group('FmEditCategorySheet — dismiss without committing', () {
    testWidgets('tapping the backdrop closes without calling onDone',
        (tester) async {
      var doneCalled = false;
      await _open(
        tester,
        currentName: 'Dairy',
        onDone: (String name) => doneCalled = true,
      );

      await tester.enterText(
        find.byKey(const Key('fm-edit-category-name-field')),
        'Should not commit',
      );
      // Tap far outside the sheet — the modal barrier.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(doneCalled, isFalse);
      expect(find.byKey(const Key('fm-edit-category-sheet')), findsNothing);
    });

    testWidgets(
        'dragging the handle past the threshold dismisses without '
        'calling onDone', (tester) async {
      var doneCalled = false;
      await _open(
        tester,
        currentName: 'Dairy',
        onDone: (String name) => doneCalled = true,
      );

      await tester.enterText(
        find.byKey(const Key('fm-edit-category-name-field')),
        'Should not commit',
      );
      await tester.drag(
        find.byKey(const Key('fm-bottom-sheet-handle')),
        const Offset(0, 120),
      );
      await tester.pumpAndSettle();

      expect(doneCalled, isFalse);
      expect(find.byKey(const Key('fm-edit-category-sheet')), findsNothing);
    });
  });

  group('FmEditCategorySheet — realistic device widths (regression)', () {
    // Guards against the RenderFlex-overflow class of bug a critic already
    // caught elsewhere in this build-out (a Row with a long text label and
    // no Expanded/Flexible) — flutter test's default 800x600 surface never
    // exercises real phone widths.
    for (final double width in <double>[360, 412]) {
      testWidgets('no overflow at ${width}dp with a long category name',
          (tester) async {
        final FlutterExceptionHandler? previousOnError = FlutterError.onError;
        final List<FlutterErrorDetails> errors = <FlutterErrorDetails>[];
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = previousOnError);

        await tester.binding.setSurfaceSize(Size(width, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await _open(
          tester,
          currentName:
              'Fruit, Vegetables & Fresh Produce (Extra Long Category Name)',
        );

        expect(errors, isEmpty, reason: 'expected no RenderFlex overflow');
      });
    }
  });
}
