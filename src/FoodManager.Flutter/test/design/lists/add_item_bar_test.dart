import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Widget _wrap(Widget child, {double width = 412}) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(body: SizedBox(width: width, child: child)),
  );
}

void main() {
  group('FmAddItemBar', () {
    testWidgets('typing a name and submitting invokes onSubmit with the '
        'default quantity of 1', (tester) async {
      String? submittedName;
      int? submittedQty;
      await tester.pumpWidget(
        _wrap(
          FmAddItemBar(
            onSubmit: (name, qty) {
              submittedName = name;
              submittedQty = qty;
            },
          ),
        ),
      );

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Milk');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();

      expect(submittedName, 'Milk');
      expect(submittedQty, 1);
    });

    testWidgets('the increment/decrement buttons adjust the submitted quantity',
        (tester) async {
      int? submittedQty;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (name, qty) => submittedQty = qty).let(_wrap),
      );

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Eggs');
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-qty-inc')));
      await tester.tap(find.byKey(const Key('fm-add-item-bar-qty-inc')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();

      expect(submittedQty, 3);
    });

    testWidgets('quantity never goes below zero', (tester) async {
      int? submittedQty;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (name, qty) => submittedQty = qty).let(_wrap),
      );

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Eggs');
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('fm-add-item-bar-qty-dec')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();

      expect(submittedQty, 0);
    });

    testWidgets('submitting an empty name is a silent no-op', (tester) async {
      var called = false;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (_, __) => called = true).let(_wrap),
      );

      final GestureDetector submit = tester.widget<GestureDetector>(
        find.byKey(const Key('fm-add-item-bar-submit')),
      );
      expect(submit.onTap, isNull);
      expect(called, isFalse);
    });

    testWidgets('after submitting, the fields reset (name cleared, qty back to 1)',
        (tester) async {
      await tester.pumpWidget(FmAddItemBar(onSubmit: (_, __) {}).let(_wrap));

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Milk');
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-qty-inc')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();

      final TextField nameField = tester.widget<TextField>(
        find.byKey(const Key('fm-add-item-bar-name')),
      );
      expect(nameField.controller!.text, isEmpty);
      final TextField qtyField = tester.widget<TextField>(
        find.byKey(const Key('fm-add-item-bar-qty')),
      );
      expect(qtyField.controller!.text, '1');
    });

    testWidgets('lays out without overflow at a narrow 360dp width',
        (tester) async {
      await tester.pumpWidget(
        _wrap(FmAddItemBar(onSubmit: (_, __) {}), width: 360),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the quantity stepper buttons are disabled until a name is typed',
        (tester) async {
      await tester.pumpWidget(FmAddItemBar(onSubmit: (_, __) {}).let(_wrap));

      final GestureDetector inc = tester.widget<GestureDetector>(
        find.byKey(const Key('fm-add-item-bar-qty-inc')),
      );
      expect(inc.onTap, isNull);

      final TextField qtyField = tester.widget<TextField>(
        find.byKey(const Key('fm-add-item-bar-qty')),
      );
      expect(qtyField.enabled, isFalse);
    });
  });
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
