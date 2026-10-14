import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';

// Smart item suggestions (#77): FmAddItemBar only *shows* the chips it is given and reports what
// the user types; which suggestions to show is decided by the page.

Widget _wrap(Widget child, {double width = 412}) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(body: SizedBox(width: width, child: child)),
  );
}

const Key _row = Key('fm-add-item-bar-suggestions');

void main() {
  testWidgets('with no suggestions the bar has no suggestion row at all (free users see no change)', (tester) async {
    await tester.pumpWidget(_wrap(FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {})));

    expect(find.byKey(_row), findsNothing);
  });

  testWidgets('shows one chip per suggestion', (tester) async {
    await tester.pumpWidget(
      _wrap(FmAddItemBar(
        onSubmit: (_, __, {required bool viaKeyboard}) {},
        suggestions: const <String>['Milk', 'Eggs', 'Bread'],
      )),
    );

    expect(find.byKey(_row), findsOneWidget);
    for (final String name in <String>['Milk', 'Eggs', 'Bread']) {
      expect(find.byKey(Key('fm-add-item-bar-suggestion-$name')), findsOneWidget);
    }
  });

  testWidgets('tapping a chip submits that name with the current quantity, as a button add', (tester) async {
    String? name;
    int? qty;
    bool? capturedViaKeyboard;
    await tester.pumpWidget(
      _wrap(FmAddItemBar(
        onSubmit: (n, q, {required bool viaKeyboard}) {
          name = n;
          qty = q;
          capturedViaKeyboard = viaKeyboard;
        },
        suggestions: const <String>['Milk', 'Eggs'],
      )),
    );

    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'e');
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-qty-inc')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-suggestion-Eggs')));
    await tester.pump();

    expect(name, 'Eggs');
    expect(qty, 2);
    expect(capturedViaKeyboard, isFalse);
    final TextField field = tester.widget(find.byKey(const Key('fm-add-item-bar-name')));
    expect(field.controller!.text, isEmpty);
  });

  testWidgets('a chip can be tapped with no text typed (it adds the Item)', (tester) async {
    String? name;
    await tester.pumpWidget(
      _wrap(FmAddItemBar(
        onSubmit: (n, _, {required bool viaKeyboard}) => name = n,
        suggestions: const <String>['Milk'],
      )),
    );

    await tester.tap(find.byKey(const Key('fm-add-item-bar-suggestion-Milk')));
    await tester.pump();

    expect(name, 'Milk');
  });

  testWidgets('chips have a tap target at least 48dp tall', (tester) async {
    await tester.pumpWidget(
      _wrap(FmAddItemBar(onSubmit: (_, __, {required bool viaKeyboard}) {}, suggestions: const <String>['Milk'])),
    );

    expect(tester.getSize(find.byKey(const Key('fm-add-item-bar-suggestion-Milk'))).height, greaterThanOrEqualTo(48));
  });

  testWidgets('onQueryChanged reports typing and focus', (tester) async {
    final List<(String, bool)> calls = <(String, bool)>[];
    await tester.pumpWidget(
      _wrap(FmAddItemBar(
        onSubmit: (_, __, {required bool viaKeyboard}) {},
        onQueryChanged: (String text, {required bool focused}) => calls.add((text, focused)),
      )),
    );

    await tester.tap(find.byKey(const Key('fm-add-item-bar-name')));
    await tester.pump();
    expect(calls.last, ('', true));

    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'mi');
    await tester.pump();
    expect(calls.last, ('mi', true));

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(calls.last.$2, isFalse);
  });

  testWidgets('many chips scroll sideways instead of overflowing at 360dp', (tester) async {
    await tester.pumpWidget(
      _wrap(
        FmAddItemBar(
          onSubmit: (_, __, {required bool viaKeyboard}) {},
          suggestions: List<String>.generate(10, (int i) => 'Suggestion number $i'),
        ),
        width: 360,
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
