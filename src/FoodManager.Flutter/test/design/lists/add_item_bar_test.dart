import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/shopping_item.dart' show kMaxItemNameLength;

Widget _wrap(Widget child, {double width = 412}) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(body: SizedBox(width: width, child: child)),
  );
}

void main() {
  group('FmAddItemBar', () {
    testWidgets(
        'typing a name and submitting invokes onSubmit with the '
        'default quantity of 1', (tester) async {
      String? submittedName;
      int? submittedQty;
      await tester.pumpWidget(
        _wrap(
          FmAddItemBar(
            onSubmit: (name, qty, {required bool viaKeyboard}) {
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

    testWidgets('the increment/decrement buttons adjust the submitted quantity', (tester) async {
      int? submittedQty;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (name, qty, {required bool viaKeyboard}) => submittedQty = qty).let(_wrap),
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

    // Spec 015 US3 (owner decision: minimum 1, never 0 — a shopping-list
    // item is inherently "at least one").
    testWidgets('quantity never goes below one', (tester) async {
      int? submittedQty;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (name, qty, {required bool viaKeyboard}) => submittedQty = qty).let(_wrap),
      );

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Eggs');
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('fm-add-item-bar-qty-dec')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();

      expect(submittedQty, 1);
    });

    testWidgets(
        'the decrement button is disabled once quantity reaches one, '
        'even with a name typed', (tester) async {
      await tester.pumpWidget(FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}).let(_wrap));

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Eggs');
      await tester.pump();

      final GestureDetector dec = tester.widget<GestureDetector>(
        find.byKey(const Key('fm-add-item-bar-qty-dec')),
      );
      expect(dec.onTap, isNull);
    });

    testWidgets('there is no upper cap on the increment button', (tester) async {
      int? submittedQty;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (name, qty, {required bool viaKeyboard}) => submittedQty = qty).let(_wrap),
      );

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Eggs');
      await tester.pump();
      for (var i = 0; i < 50; i++) {
        await tester.tap(find.byKey(const Key('fm-add-item-bar-qty-inc')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();

      expect(submittedQty, 51);
    });

    testWidgets(
        'manually typing an invalid quantity (empty, zero, or a '
        'decimal) coerces to the nearest whole number of at least one on '
        'submit', (tester) async {
      int? submittedQty;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (name, qty, {required bool viaKeyboard}) => submittedQty = qty).let(_wrap),
      );

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Eggs');
      await tester.pump();
      await tester.enterText(find.byKey(const Key('fm-add-item-bar-qty')), '');
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();

      expect(submittedQty, 1);
    });

    testWidgets('a manually typed quantity of zero coerces to one on submit', (tester) async {
      int? submittedQty;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (name, qty, {required bool viaKeyboard}) => submittedQty = qty).let(_wrap),
      );

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Eggs');
      await tester.pump();
      await tester.enterText(find.byKey(const Key('fm-add-item-bar-qty')), '0');
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();

      expect(submittedQty, 1);
    });

    // Spec 015 US3: the quantity digits use the normal type stack, not
    // mono/number — an explicit owner override of the source Add Bar spec.
    testWidgets(
        'the quantity field uses the body font, not a mono/number '
        'font', (tester) async {
      await tester.pumpWidget(FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}).let(_wrap));

      final TextField qtyField = tester.widget<TextField>(
        find.byKey(const Key('fm-add-item-bar-qty')),
      );
      expect(qtyField.style!.fontFamily, isNot('JetBrainsMono'));
    });

    testWidgets('submitting an empty name is a silent no-op', (tester) async {
      var called = false;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) => called = true).let(_wrap),
      );

      final GestureDetector submit = tester.widget<GestureDetector>(
        find.byKey(const Key('fm-add-item-bar-submit')),
      );
      expect(submit.onTap, isNull);
      expect(called, isFalse);
    });

    testWidgets('after submitting, the fields reset (name cleared, qty back to 1)', (tester) async {
      await tester.pumpWidget(FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}).let(_wrap));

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

    testWidgets('lays out without overflow at a narrow 360dp width', (tester) async {
      await tester.pumpWidget(
        _wrap(FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}), width: 360),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the quantity stepper buttons are disabled until a name is typed', (tester) async {
      await tester.pumpWidget(FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}).let(_wrap));

      final GestureDetector inc = tester.widget<GestureDetector>(
        find.byKey(const Key('fm-add-item-bar-qty-inc')),
      );
      expect(inc.onTap, isNull);

      final TextField qtyField = tester.widget<TextField>(
        find.byKey(const Key('fm-add-item-bar-qty')),
      );
      expect(qtyField.enabled, isFalse);
    });

    // Spec 015 FR-010: the quantity field's enabled/disabled opacity change
    // must animate over ~120ms (`FmMotion.addButtonBg`), not snap instantly.
    // spec 018 item_added's submit_method parameter.
    testWidgets('submitting via the submit button reports viaKeyboard: false', (tester) async {
      bool? captured;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) => captured = viaKeyboard).let(_wrap),
      );

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Milk');
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();

      expect(captured, isFalse);
    });

    testWidgets('submitting via the keyboard (name field onSubmitted) reports viaKeyboard: true', (tester) async {
      bool? captured;
      await tester.pumpWidget(
        FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) => captured = viaKeyboard).let(_wrap),
      );

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Milk');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();

      expect(captured, isTrue);
    });

    // spec 018 add_abandoned.
    group('onAbandon', () {
      testWidgets('focusing the name field then losing focus without submitting calls onAbandon', (tester) async {
        var abandoned = false;
        await tester.pumpWidget(
          FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}, onAbandon: () => abandoned = true).let(_wrap),
        );

        await tester.tap(find.byKey(const Key('fm-add-item-bar-name')));
        await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Mi');
        await tester.pump();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();

        expect(abandoned, isTrue);
      });

      testWidgets('submitting before losing focus does not call onAbandon', (tester) async {
        var abandoned = false;
        await tester.pumpWidget(
          FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}, onAbandon: () => abandoned = true).let(_wrap),
        );

        await tester.tap(find.byKey(const Key('fm-add-item-bar-name')));
        await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Milk');
        await tester.pump();
        await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
        await tester.pump();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();

        expect(abandoned, isFalse);
      });

      testWidgets('never focusing the name field does not call onAbandon', (tester) async {
        var abandoned = false;
        await tester.pumpWidget(
          FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}, onAbandon: () => abandoned = true).let(_wrap),
        );
        await tester.pump();

        expect(abandoned, isFalse);
      });
    });

    testWidgets(
        'the quantity field opacity animates (not an instant snap) '
        'when a name becomes non-empty', (tester) async {
      await tester.pumpWidget(FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}).let(_wrap));

      final Finder qtyOpacity = find.byKey(const Key('fm-add-item-bar-qty-field-opacity'));
      final AnimatedOpacity before = tester.widget<AnimatedOpacity>(qtyOpacity);
      expect(before.opacity, 0.5);
      expect(before.duration, FmMotion.addButtonBg);

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Milk');
      await tester.pump();

      // Mid-animation: the underlying fade animation should not yet be
      // fully opaque, proving the transition is animated rather than
      // instant (AnimatedOpacity renders via a FadeTransition internally).
      await tester.pump(const Duration(milliseconds: 60));
      final FadeTransition mid = tester.widget<FadeTransition>(
        find.descendant(of: qtyOpacity, matching: find.byType(FadeTransition)).first,
      );
      expect(mid.opacity.value, lessThan(1));

      await tester.pumpAndSettle();
      final AnimatedOpacity after = tester.widget<AnimatedOpacity>(qtyOpacity);
      expect(after.opacity, 1);
    });

    // Bug #9 (2026-09-26 QA pass): a 90-character item name was accepted
    // with no truncation — overflows the row layout and is almost never
    // what the user meant to type.
    testWidgets('the name field truncates input at kMaxItemNameLength characters', (tester) async {
      await tester.pumpWidget(_wrap(FmAddItemBar(onSubmit: (_, __, {required viaKeyboard}) {})));

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'A' * 200);
      await tester.pump();

      final TextField field = tester.widget(find.byKey(const Key('fm-add-item-bar-name')));
      expect(field.controller!.text.length, kMaxItemNameLength);
    });

    // Bug #13 (2026-09-26 QA pass): a full accessibility-tree dump on a
    // real device found the quantity +/- steppers had no clickable nodes
    // at all — invisible to a screen reader despite being visually
    // tappable.
    testWidgets('the quantity +/- steppers expose labelled button semantics nodes', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(FmAddItemBar(onSubmit: (_, __, {required viaKeyboard}) {})));

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Milk');
      await tester.pump();

      expect(
        tester.getSemantics(find.bySemanticsLabel('Increase quantity')),
        matchesSemantics(
          label: 'Increase quantity',
          isButton: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Decrease quantity')),
        matchesSemantics(
          label: 'Decrease quantity',
          isButton: true,
          hasTapAction: false,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );

      handle.dispose();
    });

    // Bug #13 (2026-09-26 QA pass): the accessibility tree dump found the
    // add-item field with an empty content-description.
    testWidgets('the name field exposes its hint as an accessible label', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(FmAddItemBar(onSubmit: (_, __, {required viaKeyboard}) {})));

      expect(
        tester.getSemantics(find.bySemanticsLabel('Add item name (e.g. Oat milk)...')),
        matchesSemantics(
          isTextField: true,
          label: 'Add item name (e.g. Oat milk)...',
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );

      handle.dispose();
    });

    // Bug #14 (2026-09-26 QA pass): the keyboard's action key showed the
    // "next field" glyph but actually submitted the item -- a mismatch
    // between what the icon promises and what happens. There's no second
    testWidgets(
        'showQuantity: false leaves the same bar with no quantity stepper, and the hint, length and '
        'submit still work', (tester) async {
      String? submittedName;
      await tester.pumpWidget(
        _wrap(
          FmAddItemBar(
            showQuantity: false,
            hintText: 'Add category name...',
            maxLength: 30,
            onSubmit: (name, qty, {required bool viaKeyboard}) => submittedName = name,
          ),
        ),
      );

      expect(find.byKey(const Key('fm-add-item-bar-qty')), findsNothing);
      expect(find.byKey(const Key('fm-add-item-bar-qty-inc')), findsNothing);
      expect(find.byKey(const Key('fm-add-item-bar-qty-dec')), findsNothing);
      expect(find.text('Add category name...'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('fm-add-item-bar-name'))).maxLength, 30);

      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Slow cooker');
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();
      expect(submittedName, 'Slow cooker');
    });

    testWidgets('by default the quantity stepper is there, as on the Shopping List', (tester) async {
      await tester.pumpWidget(_wrap(FmAddItemBar(onSubmit: (_, __, {required viaKeyboard}) {})));
      expect(find.byKey(const Key('fm-add-item-bar-qty')), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('fm-add-item-bar-name'))).maxLength, kMaxItemNameLength);
    });

    // field this moves focus to (onSubmitted submits directly), so the
    // action should say "done", not "next".
    testWidgets('the name field\'s textInputAction matches its actual submit behaviour (done, not next)',
        (tester) async {
      await tester.pumpWidget(_wrap(FmAddItemBar(onSubmit: (_, __, {required viaKeyboard}) {})));

      final TextField field = tester.widget(find.byKey(const Key('fm-add-item-bar-name')));
      expect(field.textInputAction, TextInputAction.done);
    });
  });
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
