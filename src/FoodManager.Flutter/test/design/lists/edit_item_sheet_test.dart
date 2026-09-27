import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/shopping_item.dart' show kMaxItemNameLength;

const List<FmEditItemCategoryOption> _categories = <FmEditItemCategoryOption>[
  FmEditItemCategoryOption(id: 'c1', name: 'Dairy', icon: '🧀'),
  FmEditItemCategoryOption(id: 'c2', name: 'Produce', icon: '🥬'),
  FmEditItemCategoryOption(id: 'c3', name: 'Bakery', icon: '🍞'),
];

const List<FmEditItemCategoryOption> _categories = <FmEditItemCategoryOption>[
  FmEditItemCategoryOption(id: 'c1', name: 'Dairy', icon: '🧀'),
  FmEditItemCategoryOption(id: 'c2', name: 'Produce', icon: '🥬'),
  FmEditItemCategoryOption(id: 'c3', name: 'Bakery', icon: '🍞'),
];

Future<void> _open(
  WidgetTester tester, {
  required String name,
  String categoryId = 'c1',
  List<FmEditItemCategoryOption> categories = _categories,
  double? quantity,
  String? unit,
  String? note,
  ValueChanged<FmEditItemSheetResult>? onDone,
  VoidCallback? onDelete,
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? FmAppTheme.dark(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: ElevatedButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                backgroundColor: Colors.transparent,
                isScrollControlled: true,
                builder: (_) => FmEditItemSheet(
                  listName: 'Weekly Essentials',
                  name: name,
                  categoryId: categoryId,
                  categories: categories,
                  quantity: quantity,
                  unit: unit,
                  note: note,
                  onDone: onDone ?? (FmEditItemSheetResult r) {},
                  onDelete: onDelete ?? () {},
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
  group('FmEditItemSheet — anatomy', () {
    testWidgets('renders pre-filled with name/category/quantity/unit', (tester) async {
      await _open(tester, name: 'Milk', categoryId: 'c1', quantity: 2, unit: 'L');

      final TextField nameField = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-item-name-field')),
      );
      expect(nameField.controller!.text, 'Milk');

      expect(find.text('Dairy'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      final FmEditItemSheet sheet = tester.widget<FmEditItemSheet>(find.byType(FmEditItemSheet));
      expect(sheet.unit, 'L');
    });

    testWidgets('shows the drag handle, header, and close button', (tester) async {
      await _open(tester, name: 'Milk');

      expect(find.byKey(const Key('fm-edit-item-sheet')), findsOneWidget);
      expect(find.text('Edit Item'), findsOneWidget);
      expect(find.byKey(const Key('fm-edit-item-close')), findsOneWidget);
    });

    testWidgets('shows all four default unit chips plus a custom chip', (tester) async {
      await _open(tester, name: 'Milk');

      for (final String unit in fmEditItemSheetUnitChips) {
        expect(find.byKey(Key('fm-edit-item-unit-chip-$unit')), findsOneWidget);
      }
      expect(find.byKey(const Key('fm-edit-item-unit-chip-custom')), findsOneWidget);
    });

    testWidgets(
        'note section starts collapsed even when the item already has a '
        'note (matches spec-008 convention)', (tester) async {
      await _open(tester, name: 'Milk', note: 'Get the organic one');

      final Size wrapSize = tester.getSize(
        find.byKey(const Key('fm-edit-item-note-wrap')),
      );
      expect(wrapSize.height, 0);
      expect(find.byKey(const Key('fm-edit-item-note-field')), findsNothing);
    });
  });

  group('FmEditItemSheet — quantity stepper', () {
    testWidgets('+ increments the quantity', (tester) async {
      await _open(tester, name: 'Milk', quantity: 1);

      await tester.tap(find.byKey(const Key('fm-edit-item-qty-inc')));
      await tester.pump();

      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('- decrements the quantity, floored at 1', (tester) async {
      await _open(tester, name: 'Milk', quantity: 1);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('fm-edit-item-qty-dec')));
        await tester.pump();
      }

      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('a null seeded quantity defaults the stepper to 1', (tester) async {
      await _open(tester, name: 'Milk');

      expect(find.text('1'), findsOneWidget);
    });
  });

  group('FmEditItemSheet — category selector', () {
    testWidgets('tapping the category button opens a picker listing every category',
        (tester) async {
      await _open(tester, name: 'Milk', categoryId: 'c1');

      await tester.tap(find.byKey(const Key('fm-edit-item-category-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-edit-item-category-picker')), findsOneWidget);
      for (final FmEditItemCategoryOption c in _categories) {
        expect(find.text(c.name), findsWidgets);
      }
    });

    testWidgets('selecting a different category updates the header/selector and '
        'Save Changes reports the new categoryId', (tester) async {
      FmEditItemSheetResult? result;
      await _open(
        tester,
        name: 'Milk',
        categoryId: 'c1',
        onDone: (FmEditItemSheetResult r) => result = r,
      );

      await tester.tap(find.byKey(const Key('fm-edit-item-category-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-edit-item-category-option-c2')));
      await tester.pumpAndSettle();

      expect(find.text('Produce'), findsWidgets);

      await tester.tap(find.byKey(const Key('fm-edit-item-save')));
      await tester.pumpAndSettle();

      expect(result!.categoryId, 'c2');
    });

    testWidgets('leaving the picker untouched keeps the original category',
        (tester) async {
      FmEditItemSheetResult? result;
      await _open(
        tester,
        name: 'Milk',
        categoryId: 'c1',
        onDone: (FmEditItemSheetResult r) => result = r,
      );

      await tester.tap(find.byKey(const Key('fm-edit-item-save')));
      await tester.pumpAndSettle();

      expect(result!.categoryId, 'c1');
    });
  });

  group('FmEditItemSheet — unit chips', () {
    testWidgets('tapping a preset chip selects it', (tester) async {
      FmEditItemSheetResult? result;
      await _open(
        tester,
        name: 'Milk',
        unit: 'L',
        onDone: (FmEditItemSheetResult r) => result = r,
      );

      await tester.tap(find.byKey(const Key('fm-edit-item-unit-chip-kg')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-edit-item-save')));
      await tester.pumpAndSettle();

      expect(result!.unit, 'kg');
    });

    testWidgets('the custom chip opens a dialog and sets a non-preset unit',
        (tester) async {
      FmEditItemSheetResult? result;
      await _open(
        tester,
        name: 'Milk',
        onDone: (FmEditItemSheetResult r) => result = r,
      );

      await tester.tap(find.byKey(const Key('fm-edit-item-unit-chip-custom')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, 'bunch');
      await tester.tap(find.text('Set'));
      await tester.pumpAndSettle();

      expect(find.text('bunch'), findsOneWidget);

      await tester.tap(find.byKey(const Key('fm-edit-item-save')));
      await tester.pumpAndSettle();

      expect(result!.unit, 'bunch');
    });
  });

  group('FmEditItemSheet — More options / note section', () {
    testWidgets('tapping "More Options" expands the note field', (tester) async {
      await _open(tester, name: 'Milk');

      await tester.tap(find.byKey(const Key('fm-edit-item-more-options')));
      await tester.pumpAndSettle();

      final Size wrapSize = tester.getSize(
        find.byKey(const Key('fm-edit-item-note-wrap')),
      );
      expect(wrapSize.height, greaterThan(0));
      expect(find.byKey(const Key('fm-edit-item-note-field')), findsOneWidget);
    });

    testWidgets('tapping "More Options" again collapses it back', (tester) async {
      await _open(tester, name: 'Milk');

      await tester.tap(find.byKey(const Key('fm-edit-item-more-options')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-edit-item-more-options')));
      await tester.pumpAndSettle();

      final Size wrapSize = tester.getSize(
        find.byKey(const Key('fm-edit-item-note-wrap')),
      );
      expect(wrapSize.height, 0);
      expect(find.byKey(const Key('fm-edit-item-note-field')), findsNothing);
    });

    testWidgets('typing a note while expanded is preserved and committed',
        (tester) async {
      FmEditItemSheetResult? result;
      await _open(
        tester,
        name: 'Milk',
        onDone: (FmEditItemSheetResult r) => result = r,
      );

      await tester.tap(find.byKey(const Key('fm-edit-item-more-options')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('fm-edit-item-note-field')),
        'Get the organic one',
      );
      await tester.tap(find.byKey(const Key('fm-edit-item-save')));
      await tester.pumpAndSettle();

      expect(result!.note, 'Get the organic one');
    });
  });

  group('FmEditItemSheet — Save Changes commits', () {
    testWidgets('commits trimmed name/quantity/unit/note', (tester) async {
      FmEditItemSheetResult? result;
      await _open(
        tester,
        name: 'Milk',
        quantity: 1,
        unit: 'L',
        onDone: (FmEditItemSheetResult r) => result = r,
      );

      await tester.enterText(
        find.byKey(const Key('fm-edit-item-name-field')),
        '  Whole milk  ',
      );
      await tester.tap(find.byKey(const Key('fm-edit-item-qty-inc')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-edit-item-save')));
      await tester.pumpAndSettle();

      expect(result!.name, 'Whole milk');
      expect(result!.quantity, 2);
      expect(result!.unit, 'L');
      expect(find.byKey(const Key('fm-edit-item-sheet')), findsNothing);
    });

    testWidgets(
        'an emptied name disables Save — the only way out is Delete Item, '
        'not a silent fallback to the original name', (tester) async {
      FmEditItemSheetResult? result;
      await _open(
        tester,
        name: 'Milk',
        onDone: (FmEditItemSheetResult r) => result = r,
      );

      await tester.enterText(
        find.byKey(const Key('fm-edit-item-name-field')),
        '   ',
      );
      await tester.pump();

      final InkWell saveInkWell = tester.widget<InkWell>(find.byKey(const Key('fm-edit-item-save')));
      expect(saveInkWell.onTap, isNull);

      await tester.tap(find.byKey(const Key('fm-edit-item-save')));
      await tester.pumpAndSettle();

      expect(result, isNull);
      expect(find.byKey(const Key('fm-edit-item-sheet')), findsOneWidget);
    });

    testWidgets(
        "the name field's clear button only shows while focused, and empties "
        'it', (tester) async {
      await _open(tester, name: 'Milk');

      expect(find.byKey(const Key('fm-edit-item-name-clear')), findsNothing);

      await tester.tap(find.byKey(const Key('fm-edit-item-name-field')));
      await tester.pump();

      expect(find.byKey(const Key('fm-edit-item-name-clear')), findsOneWidget);

      await tester.tap(find.byKey(const Key('fm-edit-item-name-clear')));
      await tester.pump();

      final TextField nameField = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-item-name-field')),
      );
      expect(nameField.controller!.text, isEmpty);
      // Emptying it hides the clear button again (nothing left to clear).
      expect(find.byKey(const Key('fm-edit-item-name-clear')), findsNothing);
    });
  });

  group('FmEditItemSheet — Delete Item', () {
    testWidgets('tapping Delete Item closes the sheet and calls onDelete',
        (tester) async {
      var deleteCalled = false;
      var doneCalled = false;
      await _open(
        tester,
        name: 'Milk',
        onDone: (FmEditItemSheetResult r) => doneCalled = true,
        onDelete: () => deleteCalled = true,
      );

      await tester.tap(find.byKey(const Key('fm-edit-item-delete')));
      await tester.pumpAndSettle();

      expect(deleteCalled, isTrue);
      expect(doneCalled, isFalse);
      expect(find.byKey(const Key('fm-edit-item-sheet')), findsNothing);
    });
  });

  group('FmEditItemSheet — dismiss without committing', () {
    testWidgets('tapping the backdrop closes without calling onDone', (tester) async {
      var doneCalled = false;
      await _open(
        tester,
        name: 'Milk',
        onDone: (FmEditItemSheetResult r) => doneCalled = true,
      );

      await tester.enterText(
        find.byKey(const Key('fm-edit-item-name-field')),
        'Should not commit',
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(doneCalled, isFalse);
      expect(find.byKey(const Key('fm-edit-item-sheet')), findsNothing);
    });

    testWidgets('tapping the close button closes without calling onDone',
        (tester) async {
      var doneCalled = false;
      await _open(
        tester,
        name: 'Milk',
        onDone: (FmEditItemSheetResult r) => doneCalled = true,
      );

      await tester.tap(find.byKey(const Key('fm-edit-item-close')));
      await tester.pumpAndSettle();

      expect(doneCalled, isFalse);
      expect(find.byKey(const Key('fm-edit-item-sheet')), findsNothing);
    });
  });

  group('FmEditItemSheet — realistic device widths (regression)', () {
    // Guards against the RenderFlex-overflow class of bug prior sheets in
    // this design system have already hit (a Row with a long text label and
    // no Expanded/Flexible) — flutter test's default 800x600 surface never
    // exercises real phone widths.
    for (final double width in <double>[360, 412]) {
      testWidgets(
          'no overflow at ${width}dp with a long item/category/note, note '
          'expanded', (tester) async {
        final FlutterExceptionHandler? previousOnError = FlutterError.onError;
        final List<FlutterErrorDetails> errors = <FlutterErrorDetails>[];
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = previousOnError);

        await tester.binding.setSurfaceSize(Size(width, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await _open(
          tester,
          name: 'Extra Virgin Cold-Pressed Organic Olive Oil From The Mediterranean Coast',
          categoryId: 'c1',
          categories: const <FmEditItemCategoryOption>[
            FmEditItemCategoryOption(
              id: 'c1',
              name: 'Tinned & Jarred Goods (Pantry Overflow Category)',
              icon: '🫙',
            ),
          ],
          quantity: 12345,
          unit: 'mL',
          note: 'Only buy the one from the specific shop near the old train station, not the supermarket brand',
        );

        await tester.tap(find.byKey(const Key('fm-edit-item-more-options')));
        await tester.pumpAndSettle();

        expect(errors, isEmpty, reason: 'expected no RenderFlex overflow');
      });
    }
  });

  // Bug #9 (2026-09-26 QA pass): matches the same limit added to the add
  // bar's name field.
  testWidgets('the name field truncates input at kMaxItemNameLength characters', (tester) async {
    await _open(tester, name: 'Milk');

    await tester.enterText(find.byKey(const Key('fm-edit-item-name-field')), 'A' * 200);
    await tester.pump();

    final TextField field = tester.widget(find.byKey(const Key('fm-edit-item-name-field')));
    expect(field.controller!.text.length, kMaxItemNameLength);
  });
}
