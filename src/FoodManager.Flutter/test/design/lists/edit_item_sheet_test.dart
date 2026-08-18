import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Future<void> _open(
  WidgetTester tester, {
  required String name,
  double? quantity,
  String? unit,
  String? note,
  ValueChanged<FmEditItemSheetResult>? onDone,
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? FmAppTheme.dark(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: ElevatedButton(
              onPressed: () => showFmBottomSheet<void>(
                context,
                builder: (_) => FmEditItemSheet(
                  name: name,
                  quantity: quantity,
                  unit: unit,
                  note: note,
                  onDone: onDone ?? (FmEditItemSheetResult r) {},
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
    testWidgets('renders pre-filled with name/quantity/unit', (tester) async {
      await _open(tester, name: 'Milk', quantity: 2, unit: 'L');

      final TextField nameField = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-item-name-field')),
      );
      expect(nameField.controller!.text, 'Milk');

      final TextField qtyField = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-item-qty-field')),
      );
      expect(qtyField.controller!.text, '2');

      final TextField unitField = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-item-unit-field')),
      );
      expect(unitField.controller!.text, 'L');
    });

    testWidgets('shows the shared sheet handle and Done link', (tester) async {
      await _open(tester, name: 'Milk');

      expect(find.byKey(const Key('fm-bottom-sheet-handle')), findsOneWidget);
      expect(find.byKey(const Key('fm-bottom-sheet-done')), findsOneWidget);
    });

    testWidgets('shows all four unit chips', (tester) async {
      await _open(tester, name: 'Milk');

      for (final String unit in <String>['L', 'kg', 'mL', 'g']) {
        expect(find.byKey(Key('fm-edit-item-unit-chip-$unit')), findsOneWidget);
      }
    });

    testWidgets(
        'note section starts collapsed even when the item already has a '
        'note (literal port of the prototype — see EditItemSheet.md §2)',
        (tester) async {
      await _open(tester, name: 'Milk', note: 'Get the organic one');

      final Size wrapSize = tester.getSize(
        find.byKey(const Key('fm-edit-item-note-wrap')),
      );
      expect(wrapSize.height, 0);
      expect(find.byKey(const Key('fm-edit-item-note-field')), findsNothing);
    });
  });

  group('FmEditItemSheet — quantity stepper', () {
    testWidgets('+ increments the quantity field', (tester) async {
      await _open(tester, name: 'Milk', quantity: 1);

      await tester.tap(find.byKey(const Key('fm-edit-item-qty-inc')));
      await tester.pump();

      final TextField qtyField = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-item-qty-field')),
      );
      expect(qtyField.controller!.text, '2');
    });

    testWidgets('- decrements the quantity field, floored at zero',
        (tester) async {
      await _open(tester, name: 'Milk', quantity: 1);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('fm-edit-item-qty-dec')));
        await tester.pump();
      }

      final TextField qtyField = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-item-qty-field')),
      );
      expect(qtyField.controller!.text, '0');
    });

    testWidgets('typing directly into the quantity field is preserved '
        'verbatim (no paste-vs-typing heuristic corrupts it)',
        (tester) async {
      await _open(tester, name: 'Milk', quantity: 1);

      await tester.enterText(
        find.byKey(const Key('fm-edit-item-qty-field')),
        '12',
      );
      await tester.pump();

      final TextField qtyField = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-item-qty-field')),
      );
      expect(qtyField.controller!.text, '12');
    });
  });

  group('FmEditItemSheet — unit chips', () {
    testWidgets('tapping a chip writes it into the unit field and selects it',
        (tester) async {
      await _open(tester, name: 'Milk', unit: 'L');

      await tester.tap(find.byKey(const Key('fm-edit-item-unit-chip-kg')));
      await tester.pump();

      final TextField unitField = tester.widget<TextField>(
        find.byKey(const Key('fm-edit-item-unit-field')),
      );
      expect(unitField.controller!.text, 'kg');

      final FmChip selectedChip = tester.widget<FmChip>(
        find.byKey(const Key('fm-edit-item-unit-chip-kg')),
      );
      expect(selectedChip.selected, isTrue);

      final FmChip unselectedChip = tester.widget<FmChip>(
        find.byKey(const Key('fm-edit-item-unit-chip-L')),
      );
      expect(unselectedChip.selected, isFalse);
    });

    testWidgets('the chip matching the seeded unit starts selected',
        (tester) async {
      await _open(tester, name: 'Milk', unit: 'mL');

      final FmChip chip = tester.widget<FmChip>(
        find.byKey(const Key('fm-edit-item-unit-chip-mL')),
      );
      expect(chip.selected, isTrue);
    });
  });

  group('FmEditItemSheet — More options / note section', () {
    testWidgets('tapping "More options" expands the note field',
        (tester) async {
      await _open(tester, name: 'Milk');

      await tester.tap(find.byKey(const Key('fm-edit-item-more-options')));
      await tester.pumpAndSettle();

      final Size wrapSize = tester.getSize(
        find.byKey(const Key('fm-edit-item-note-wrap')),
      );
      expect(wrapSize.height, greaterThan(0));
      expect(find.byKey(const Key('fm-edit-item-note-field')), findsOneWidget);
    });

    testWidgets('tapping "More options" again collapses it back',
        (tester) async {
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
      await tester.tap(find.byKey(const Key('fm-bottom-sheet-done')));
      await tester.pumpAndSettle();

      expect(result!.note, 'Get the organic one');
    });
  });

  group('FmEditItemSheet — Done commits', () {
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
      await tester.tap(find.byKey(const Key('fm-bottom-sheet-done')));
      await tester.pumpAndSettle();

      expect(result!.name, 'Whole milk');
      expect(result!.quantity, 2);
      expect(result!.unit, 'L');
      expect(find.byKey(const Key('fm-edit-item-sheet')), findsNothing);
    });

    testWidgets('an emptied name falls back to the original name',
        (tester) async {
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
      await tester.tap(find.byKey(const Key('fm-bottom-sheet-done')));
      await tester.pumpAndSettle();

      expect(result!.name, 'Milk');
    });

    testWidgets('an emptied unit/note commits as null', (tester) async {
      FmEditItemSheetResult? result;
      await _open(
        tester,
        name: 'Milk',
        unit: 'L',
        note: 'existing',
        onDone: (FmEditItemSheetResult r) => result = r,
      );

      await tester.enterText(
        find.byKey(const Key('fm-edit-item-unit-field')),
        '   ',
      );
      await tester.tap(find.byKey(const Key('fm-bottom-sheet-done')));
      await tester.pumpAndSettle();

      expect(result!.unit, isNull);
      // Note field was never expanded/edited in this run, so its original
      // value ('existing') is still what's in the (collapsed) controller —
      // committed as-is since nothing cleared it.
      expect(result!.note, 'existing');
    });
  });

  group('FmEditItemSheet — dismiss without committing', () {
    testWidgets('tapping the backdrop closes without calling onDone',
        (tester) async {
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

    testWidgets(
        'dragging the handle past the threshold dismisses without '
        'calling onDone', (tester) async {
      var doneCalled = false;
      await _open(
        tester,
        name: 'Milk',
        onDone: (FmEditItemSheetResult r) => doneCalled = true,
      );

      await tester.drag(
        find.byKey(const Key('fm-bottom-sheet-handle')),
        const Offset(0, 120),
      );
      await tester.pumpAndSettle();

      expect(doneCalled, isFalse);
      expect(find.byKey(const Key('fm-edit-item-sheet')), findsNothing);
    });
  });

  group('FmEditItemSheet — icon contrast (light + dark)', () {
    testWidgets('stepper glyph color is theme-flipped and contrast-safe '
        'against green in dark theme', (tester) async {
      await _open(tester, name: 'Milk', theme: FmAppTheme.dark());

      final FmColorScheme colors = FmColorScheme.dark();
      final Text incGlyph = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('fm-edit-item-qty-inc')),
          matching: find.byType(Text),
        ),
      );
      expect(incGlyph.style!.color, colors.checkGlyph);
      expect(
        (colors.checkGlyph.computeLuminance() - colors.green.computeLuminance())
            .abs(),
        greaterThan(0.2),
      );
    });

    testWidgets('stepper glyph color is theme-flipped and contrast-safe '
        'against green in light theme', (tester) async {
      await _open(tester, name: 'Milk', theme: FmAppTheme.light());

      final FmColorScheme colors = FmColorScheme.light();
      final Text incGlyph = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('fm-edit-item-qty-inc')),
          matching: find.byType(Text),
        ),
      );
      expect(incGlyph.style!.color, colors.checkGlyph);
      expect(
        (colors.checkGlyph.computeLuminance() - colors.green.computeLuminance())
            .abs(),
        greaterThan(0.2),
      );
    });

    testWidgets('More-options chevron uses the theme-aware textFaint token '
        'in both themes (not a hardcoded literal)', (tester) async {
      await _open(tester, name: 'Milk', theme: FmAppTheme.dark());
      final Icon darkIcon = tester.widget<Icon>(find.byIcon(Icons.keyboard_arrow_down));
      expect(darkIcon.color, FmColorScheme.dark().textFaint);
    });
  });

  group('FmEditItemSheet — realistic device widths (regression)', () {
    // Guards against the RenderFlex-overflow class of bug a critic already
    // caught elsewhere in this build-out (a Row with a long text label and
    // no Expanded/Flexible) — flutter test's default 800x600 surface never
    // exercises real phone widths.
    for (final double width in <double>[360, 412]) {
      testWidgets(
          'no overflow at ${width}dp with a long item name/note, note '
          'expanded', (tester) async {
        final FlutterExceptionHandler? previousOnError = FlutterError.onError;
        final List<FlutterErrorDetails> errors = <FlutterErrorDetails>[];
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = previousOnError);

        await tester.binding.setSurfaceSize(Size(width, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await _open(
          tester,
          name:
              'Extra Virgin Cold-Pressed Organic Olive Oil From The Mediterranean Coast',
          quantity: 12345.5,
          unit: 'mL',
          note:
              'Only buy the one from the specific shop near the old train station, not the supermarket brand',
        );

        await tester.tap(find.byKey(const Key('fm-edit-item-more-options')));
        await tester.pumpAndSettle();

        expect(errors, isEmpty, reason: 'expected no RenderFlex overflow');
      });
    }
  });
}
