import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

/// A parent that, like `ShoppingListPage`, hands the bar suggestions once the typed text matches one.
class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  List<String> suggestions = const <String>[];

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: FmAppTheme.light(),
      home: Scaffold(
        body: FmAddItemBar(
          suggestions: suggestions,
          onQueryChanged: (String text, {required bool focused}) =>
              setState(() => suggestions = text.startsWith('b') ? <String>['Bananas'] : const <String>[]),
          onSubmit: (String name, int qty, {required bool viaKeyboard}) {},
        ),
      ),
    );
  }
}

void main() {
  testWidgets('the name field keeps focus when suggestion chips appear and disappear', (tester) async {
    await tester.pumpWidget(const _Harness());
    final Finder field = find.byKey(const Key('fm-add-item-bar-name'));

    await tester.tap(field);
    await tester.pump();
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);

    final EditableTextState before = tester.state<EditableTextState>(find.byType(EditableText).first);

    await tester.enterText(field, 'b'); // chips appear
    await tester.pump();
    expect(
      tester.state<EditableTextState>(find.byType(EditableText).first),
      same(before),
      reason: 'the text field was rebuilt, which drops the keyboard connection',
    );
    expect(find.byKey(const Key('fm-add-item-bar-suggestions')), findsOneWidget);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue, reason: 'focus lost when chips appeared');

    await tester.enterText(field, 'x'); // chips disappear
    await tester.pump();
    expect(tester.state<EditableTextState>(find.byType(EditableText).first), same(before));
    expect(find.byKey(const Key('fm-add-item-bar-suggestions')), findsNothing);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue, reason: 'focus lost when chips vanished');
  });
}
