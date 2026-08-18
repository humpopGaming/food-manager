import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return MaterialApp(theme: FmAppTheme.dark(), home: Scaffold(body: child));
}

AnimatedContainer _submitContainer(WidgetTester tester) {
  return tester.widget<AnimatedContainer>(
    find
        .descendant(
          of: find.byKey(const Key('fm-add-category-bar-submit')),
          matching: find.byType(AnimatedContainer),
        )
        .first,
  );
}

void main() {
  group('FmAddCategoryBar', () {
    testWidgets('shows the "New category…" placeholder', (tester) async {
      await tester.pumpWidget(_wrap(FmAddCategoryBar(onSubmit: (_) {})));

      expect(find.text('New category…'), findsOneWidget);
    });

    testWidgets(
        'submit button is greenMuted and inert while the field is empty',
        (tester) async {
      var submitted = false;
      await tester.pumpWidget(
        _wrap(FmAddCategoryBar(onSubmit: (_) => submitted = true)),
      );

      final BoxDecoration deco =
          _submitContainer(tester).decoration! as BoxDecoration;
      expect(deco.color, _colors.greenMuted);

      await tester.tap(find.byKey(const Key('fm-add-category-bar-submit')));
      await tester.pump();
      expect(submitted, isFalse);
    });

    testWidgets('typing enables the submit button (green)', (tester) async {
      await tester.pumpWidget(_wrap(FmAddCategoryBar(onSubmit: (_) {})));

      await tester.enterText(
        find.byKey(const Key('fm-add-category-bar-input')),
        'produce',
      );
      await tester.pump();

      final BoxDecoration deco =
          _submitContainer(tester).decoration! as BoxDecoration;
      expect(deco.color, _colors.green);
    });

    testWidgets(
        'submits the title-cased trimmed name and clears the field',
        (tester) async {
      String? submittedName;
      await tester.pumpWidget(
        _wrap(FmAddCategoryBar(onSubmit: (String name) => submittedName = name)),
      );

      await tester.enterText(
        find.byKey(const Key('fm-add-category-bar-input')),
        '  frozen  foods  ',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-category-bar-submit')));
      await tester.pump();

      expect(submittedName, 'Frozen Foods');
      final TextField field = tester.widget<TextField>(
        find.byKey(const Key('fm-add-category-bar-input')),
      );
      expect(field.controller!.text, isEmpty);
    });

    testWidgets('Enter key submits', (tester) async {
      String? submittedName;
      await tester.pumpWidget(
        _wrap(FmAddCategoryBar(onSubmit: (String name) => submittedName = name)),
      );

      await tester.enterText(
        find.byKey(const Key('fm-add-category-bar-input')),
        'snacks',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(submittedName, 'Snacks');
    });

    testWidgets('never invokes onSubmit for an empty/whitespace field',
        (tester) async {
      var submitted = false;
      await tester.pumpWidget(
        _wrap(FmAddCategoryBar(onSubmit: (_) => submitted = true)),
      );

      await tester.enterText(
        find.byKey(const Key('fm-add-category-bar-input')),
        '   ',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-category-bar-submit')));
      await tester.pump();

      expect(submitted, isFalse);
    });

    testWidgets('renders without overflow at a realistic 360dp phone width',
        (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(FmAddCategoryBar(onSubmit: (_) {})));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });
}
