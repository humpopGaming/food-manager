import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

final DateTime _joinedFirst = DateTime.utc(2026, 8, 1, 9);
final DateTime _joinedSecond = DateTime.utc(2026, 9, 5, 14, 22);

List<FmCollaboratorPerson> _twoPeople() => <FmCollaboratorPerson>[
      FmCollaboratorPerson(id: 'owner-device', label: 'Mum', isOwner: true, joinedAt: _joinedFirst),
      FmCollaboratorPerson(id: 'device-2', label: "Sam's phone", isOwner: false, joinedAt: _joinedSecond),
    ];

Future<void> _open(
  WidgetTester tester, {
  required List<FmCollaboratorPerson> people,
  required String viewerDeviceId,
  required bool viewerIsOwner,
  Future<void> Function(FmCollaboratorPerson person)? onRemovePerson,
  Future<void> Function(FmCollaboratorPerson person)? onLeave,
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
                  viewerDeviceId: viewerDeviceId,
                  viewerIsOwner: viewerIsOwner,
                  onRemovePerson: onRemovePerson ?? (_) async {},
                  onLeave: onLeave ?? (_) async {},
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
    testWidgets('renders each member by Label, not name/email', (tester) async {
      await _open(tester, people: _twoPeople(), viewerDeviceId: 'owner-device', viewerIsOwner: true);

      expect(find.text('Mum'), findsOneWidget);
      expect(find.text("Sam's phone"), findsOneWidget);
      expect(find.textContaining('@'), findsNothing);
    });

    testWidgets('tags the owner row "Owner"', (tester) async {
      await _open(tester, people: _twoPeople(), viewerDeviceId: 'owner-device', viewerIsOwner: true);

      expect(find.text('Owner'), findsOneWidget);
    });

    testWidgets('shows each member\'s joined date as muted text', (tester) async {
      await _open(tester, people: _twoPeople(), viewerDeviceId: 'owner-device', viewerIsOwner: true);

      final Text joinedText = tester.widget(find.textContaining('Sep 5, 2026'));
      final FmColorScheme colors = tester.element(find.byType(FmCollaboratorsSheet)).fmColors;
      expect(joinedText.style?.color, colors.textMuted);
    });
  });

  group('FmCollaboratorsSheet — actions', () {
    testWidgets('owner sees a remove affordance on non-owner rows, not their own', (tester) async {
      await _open(tester, people: _twoPeople(), viewerDeviceId: 'owner-device', viewerIsOwner: true);

      expect(find.byKey(const Key('fm-collaborators-sheet-remove-device-2')), findsOneWidget);
      expect(find.byKey(const Key('fm-collaborators-sheet-remove-owner-device')), findsNothing);
      expect(find.byKey(const Key('fm-collaborators-sheet-leave-owner-device')), findsNothing);
    });

    testWidgets('non-owner member sees a leave affordance only on their own row', (tester) async {
      await _open(tester, people: _twoPeople(), viewerDeviceId: 'device-2', viewerIsOwner: false);

      expect(find.byKey(const Key('fm-collaborators-sheet-leave-device-2')), findsOneWidget);
      expect(find.byKey(const Key('fm-collaborators-sheet-remove-owner-device')), findsNothing);
      expect(find.byKey(const Key('fm-collaborators-sheet-remove-device-2')), findsNothing);
    });

    testWidgets('confirming remove invokes onRemovePerson with the right person', (tester) async {
      FmCollaboratorPerson? removedPerson;
      await _open(
        tester,
        people: _twoPeople(),
        viewerDeviceId: 'owner-device',
        viewerIsOwner: true,
        onRemovePerson: (FmCollaboratorPerson person) async {
          removedPerson = person;
        },
      );

      await tester.tap(find.byKey(const Key('fm-collaborators-sheet-remove-device-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Yes, Remove Sam's phone"));
      await tester.pumpAndSettle();

      expect(removedPerson?.id, 'device-2');
    });

    testWidgets('confirming leave invokes onLeave with the viewer\'s own row', (tester) async {
      FmCollaboratorPerson? leftPerson;
      await _open(
        tester,
        people: _twoPeople(),
        viewerDeviceId: 'device-2',
        viewerIsOwner: false,
        onLeave: (FmCollaboratorPerson person) async {
          leftPerson = person;
        },
      );

      await tester.tap(find.byKey(const Key('fm-collaborators-sheet-leave-device-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes, Leave List'));
      await tester.pumpAndSettle();

      expect(leftPerson?.id, 'device-2');
    });
  });

  group('FmCollaboratorsSheet — dismissal', () {
    testWidgets('Done closes the sheet', (tester) async {
      await _open(tester, people: _twoPeople(), viewerDeviceId: 'owner-device', viewerIsOwner: true);

      expect(find.byKey(const Key('fm-collaborators-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('fm-collaborators-sheet-done')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-collaborators-sheet')), findsNothing);
    });
  });

  // The server names members by a random member id, never the device id (ea5dfc2), and says which
  // row is the caller's with `isYou` (spec 036, FR-001).
  group('FmCollaboratorsSheet — your own row, by isYou', () {
    List<FmCollaboratorPerson> people({required bool youOwn}) => <FmCollaboratorPerson>[
          FmCollaboratorPerson(id: 'member-1', label: 'Mum', isOwner: true, isYou: youOwn, joinedAt: _joinedFirst),
          FmCollaboratorPerson(id: 'member-2', label: 'Sam', isOwner: false, isYou: !youOwn, joinedAt: _joinedSecond),
        ];

    testWidgets('an owner gets no remove on their own row', (tester) async {
      await _open(tester, people: people(youOwn: true), viewerDeviceId: 'my-device', viewerIsOwner: true);

      expect(find.byKey(const Key('fm-collaborators-sheet-remove-member-1')), findsNothing);
      expect(find.byKey(const Key('fm-collaborators-sheet-remove-member-2')), findsOneWidget);
    });

    testWidgets('a joined member gets Leave on their own row only', (tester) async {
      await _open(tester, people: people(youOwn: false), viewerDeviceId: 'my-device', viewerIsOwner: false);

      expect(find.text('Leave'), findsOneWidget);
    });
  });
}
