import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(body: child),
  );
}

AnimatedContainer _submitContainer(WidgetTester tester) {
  return tester.widget<AnimatedContainer>(
    find
        .descendant(
          of: find.byKey(const Key('fm-add-list-bar-submit')),
          matching: find.byType(AnimatedContainer),
        )
        .first,
  );
}

void main() {
  group('fmTitleCase', () {
    test('trims, collapses whitespace, and title-cases each word', () {
      expect(fmTitleCase('  whole   foods  '), 'Whole Foods');
      expect(fmTitleCase('camping trip'), 'Camping Trip');
      expect(fmTitleCase('a'), 'A');
    });
  });

  group('FmAddListBar', () {
    testWidgets('shows the floating "Name" label and "Add a list" hint',
        (tester) async {
      await tester.pumpWidget(_wrap(FmAddListBar(onSubmit: (_) {})));

      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Add a list'), findsOneWidget);
    });

    testWidgets(
        'submit button is disabled (background/icon dimmed) while the '
        'field is empty', (tester) async {
      await tester.pumpWidget(_wrap(FmAddListBar(onSubmit: (_) {})));

      final BoxDecoration decoration =
          _submitContainer(tester).decoration! as BoxDecoration;
      expect(decoration.color, _colors.border);
    });

    testWidgets(
        'submit button enables (green background) once the field has '
        'non-whitespace text', (tester) async {
      await tester.pumpWidget(_wrap(FmAddListBar(onSubmit: (_) {})));

      await tester.enterText(
        find.byKey(const Key('fm-add-list-bar-input')),
        'milk',
      );
      await tester.pump();

      final BoxDecoration decoration =
          _submitContainer(tester).decoration! as BoxDecoration;
      expect(decoration.color, _colors.green);
    });

    testWidgets(
        'whitespace-only input keeps the submit button disabled',
        (tester) async {
      await tester.pumpWidget(_wrap(FmAddListBar(onSubmit: (_) {})));

      await tester.enterText(
        find.byKey(const Key('fm-add-list-bar-input')),
        '   ',
      );
      await tester.pump();

      final BoxDecoration decoration =
          _submitContainer(tester).decoration! as BoxDecoration;
      expect(decoration.color, _colors.border);
    });

    testWidgets(
        'tapping the submit button invokes onSubmit with the title-cased '
        'name and clears the field', (tester) async {
      String? submitted;
      await tester.pumpWidget(
        _wrap(FmAddListBar(onSubmit: (String name) => submitted = name)),
      );

      await tester.enterText(
        find.byKey(const Key('fm-add-list-bar-input')),
        'whole foods',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-list-bar-submit')));
      await tester.pump();

      expect(submitted, 'Whole Foods');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('fm-add-list-bar-input')))
            .controller!
            .text,
        isEmpty,
      );
    });

    testWidgets('pressing Enter submits the title-cased name',
        (tester) async {
      String? submitted;
      await tester.pumpWidget(
        _wrap(FmAddListBar(onSubmit: (String name) => submitted = name)),
      );

      await tester.enterText(
        find.byKey(const Key('fm-add-list-bar-input')),
        'camping trip',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(submitted, 'Camping Trip');
    });

    testWidgets('tapping submit while empty is a silent no-op',
        (tester) async {
      var called = false;
      await tester.pumpWidget(
        _wrap(FmAddListBar(onSubmit: (_) => called = true)),
      );

      await tester.tap(find.byKey(const Key('fm-add-list-bar-submit')));
      await tester.pump();

      expect(called, isFalse);
    });
  });
}
