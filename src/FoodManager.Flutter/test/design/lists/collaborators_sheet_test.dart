import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const List<FmCollaboratorPerson> _twoPeople = <FmCollaboratorPerson>[
  FmCollaboratorPerson(id: '1', name: 'Priya Patel', email: 'priya@example.com'),
  FmCollaboratorPerson(id: '2', name: 'Sam Rivera', email: 'sam@example.com'),
];

Future<void> _open(
  WidgetTester tester, {
  required List<FmCollaboratorPerson> people,
  Future<void> Function(FmCollaboratorPerson person)? onRemovePerson,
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
                builder: (_) => FmCollaboratorsSheet(
                  people: people,
                  onRemovePerson: onRemovePerson ?? (_) async {},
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
  group('FmCollaboratorsSheet — anatomy', () {
    testWidgets('renders header title and Done link', (tester) async {
      await _open(tester, people: _twoPeople);

      expect(find.text('Shared with'), findsOneWidget);
      expect(find.byKey(const Key('fm-collaborators-sheet-done')), findsOneWidget);
    });

    testWidgets('renders a row per person with name and email', (tester) async {
      await _open(tester, people: _twoPeople);

      expect(find.text('Priya Patel'), findsOneWidget);
      expect(find.text('priya@example.com'), findsOneWidget);
      expect(find.text('Sam Rivera'), findsOneWidget);
      expect(find.text('sam@example.com'), findsOneWidget);
      expect(
        find.byKey(const Key('fm-collaborators-sheet-row-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('fm-collaborators-sheet-row-2')),
        findsOneWidget,
      );
    });

    testWidgets('renders a remove button per row', (tester) async {
      await _open(tester, people: _twoPeople);

      expect(
        find.byKey(const Key('fm-collaborators-sheet-remove-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('fm-collaborators-sheet-remove-2')),
        findsOneWidget,
      );
    });

    testWidgets('renders no rows and no crash for an empty person list',
        (tester) async {
      await _open(tester, people: const <FmCollaboratorPerson>[]);

      expect(find.text('Shared with'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
      expect(
        find.byKey(const Key('fm-collaborators-sheet-row-1')),
        findsNothing,
      );
    });
  });

  group('FmCollaboratorsSheet — remove flow', () {
    testWidgets('tapping remove opens a confirm dialog, not an immediate removal',
        (tester) async {
      bool removed = false;
      await _open(
        tester,
        people: _twoPeople,
        onRemovePerson: (FmCollaboratorPerson person) async {
          removed = true;
        },
      );

      await tester.tap(find.byKey(const Key('fm-collaborators-sheet-remove-1')));
      await tester.pumpAndSettle();

      expect(find.text('Remove this person?'), findsOneWidget);
      expect(find.text("They'll lose access to this shopping list."),
          findsOneWidget);
      expect(removed, isFalse);
      // Row still present — nothing removed yet.
      expect(find.text('Priya Patel'), findsOneWidget);
    });

    testWidgets('confirming remove invokes onRemovePerson with the right person',
        (tester) async {
      FmCollaboratorPerson? removedPerson;
      await _open(
        tester,
        people: _twoPeople,
        onRemovePerson: (FmCollaboratorPerson person) async {
          removedPerson = person;
        },
      );

      await tester.tap(find.byKey(const Key('fm-collaborators-sheet-remove-1')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('fm-confirm-dialog-confirm')));
      await tester.pumpAndSettle();

      expect(removedPerson?.id, '1');
      expect(removedPerson?.name, 'Priya Patel');
    });

    testWidgets('cancelling the confirm dialog does not invoke onRemovePerson',
        (tester) async {
      bool removed = false;
      await _open(
        tester,
        people: _twoPeople,
        onRemovePerson: (FmCollaboratorPerson person) async {
          removed = true;
        },
      );

      await tester.tap(find.byKey(const Key('fm-collaborators-sheet-remove-1')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('fm-confirm-dialog-cancel')));
      await tester.pumpAndSettle();

      expect(removed, isFalse);
      expect(find.text('Remove this person?'), findsNothing);
      expect(find.text('Priya Patel'), findsOneWidget);
    });
  });

  group('FmCollaboratorsSheet — dismissal', () {
    testWidgets('Done closes the sheet', (tester) async {
      await _open(tester, people: _twoPeople);

      expect(find.byKey(const Key('fm-collaborators-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('fm-collaborators-sheet-done')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-collaborators-sheet')), findsNothing);
    });
  });
}
