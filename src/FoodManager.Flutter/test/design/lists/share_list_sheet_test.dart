import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

final List<FmCollaboratorPerson> _people = <FmCollaboratorPerson>[
  FmCollaboratorPerson(id: 'owner-device', label: 'Priya', isOwner: true, joinedAt: DateTime(2026, 1, 1)),
  FmCollaboratorPerson(id: 'member-device', label: 'Alex', isOwner: false, joinedAt: DateTime(2026, 2, 1)),
];

Future<void> _open(
  WidgetTester tester, {
  required Future<FmShareInviteResult> Function(String name) generateInvite,
  Future<List<FmCollaboratorPerson>> Function()? loadCollaborators,
  void Function(String code)? onShareText,
  void Function(String code)? onShareWhatsApp,
  void Function(String code)? onCopyCode,
  String viewerDeviceId = 'owner-device',
  ValueListenable<bool>? isOffline,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: FmAppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: ElevatedButton(
              onPressed: () => showFmShareListSheet(
                context,
                listName: 'Weekly Essentials & Groceries',
                viewerDeviceId: viewerDeviceId,
                generateInvite: generateInvite,
                loadCollaborators: loadCollaborators ?? () async => _people,
                onShareText: onShareText,
                onShareWhatsApp: onShareWhatsApp,
                onCopyCode: onCopyCode,
                isOffline: isOffline,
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
  group('FmShareListSheet — header', () {
    // Issue #46: no header X; dismissal is scrim tap / swipe / back.
    testWidgets('shows the list name as the subtitle and no close button', (tester) async {
      await _open(
        tester,
        generateInvite: (String name) async =>
            FmShareInviteResult(code: '12345', expiresAt: DateTime.now().add(const Duration(hours: 1))),
      );

      expect(find.text('Share Shopping List'), findsOneWidget);
      expect(find.text('Weekly Essentials & Groceries'), findsOneWidget);
      expect(find.byKey(const Key('fm-share-list-close')), findsNothing);

      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-share-list-sheet')), findsNothing);
    });

    // Bug #15 (2026-09-26 QA pass): this sheet told users to look for
    // "Settings -> Join via code", but the actual Settings section is
    // labelled "Redeem invite code" -- a user following these instructions
    // finds no matching heading.
    testWidgets('points to the Settings section by its real heading, "Redeem invite code"',
        (tester) async {
      await _open(
        tester,
        generateInvite: (String name) async =>
            FmShareInviteResult(code: '12345', expiresAt: DateTime.now().add(const Duration(hours: 1))),
      );
      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Sam');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Redeem invite code'), findsOneWidget);
      expect(find.textContaining('Join via code'), findsNothing);
    });
  });

  group('FmShareListSheet — generating a code', () {
    testWidgets('no code shown before generating; Generate disabled until a name is entered', (tester) async {
      await _open(
        tester,
        generateInvite: (String name) async =>
            FmShareInviteResult(code: '00000', expiresAt: DateTime.now().add(const Duration(hours: 1))),
      );

      expect(find.byKey(const Key('fm-share-list-code')), findsNothing);
      final Finder generate = find.byKey(const Key('fm-share-list-generate'));
      expect(generate, findsOneWidget);
      expect(tester.widget<InkWell>(generate).onTap, isNull);
    });

    testWidgets('entering a name and generating reveals the real code and expiry', (tester) async {
      String? nameSeen;
      await _open(
        tester,
        generateInvite: (String name) async {
          nameSeen = name;
          return FmShareInviteResult(code: '48213', expiresAt: DateTime.now().add(const Duration(hours: 1)));
        },
      );

      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Alex & Jamie');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();

      expect(nameSeen, 'Alex & Jamie');
      expect(find.text('48213'), findsOneWidget);
      expect(find.textContaining('Active'), findsOneWidget);
      expect(find.byKey(const Key('fm-share-list-generate')), findsNothing);
      expect(find.byKey(const Key('fm-share-list-code-card')), findsOneWidget);
    });

    testWidgets('shows an error and retry when generateInvite throws', (tester) async {
      int attempts = 0;
      await _open(
        tester,
        generateInvite: (String name) async {
          attempts++;
          if (attempts == 1) {
            throw Exception('network down');
          }
          return FmShareInviteResult(code: '33333', expiresAt: DateTime.now().add(const Duration(hours: 1)));
        },
      );

      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Alex');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not generate'), findsOneWidget);
      expect(attempts, 1);

      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.text('33333'), findsOneWidget);
    });

    testWidgets('Regenerate re-runs generateInvite for a fresh code', (tester) async {
      int calls = 0;
      await _open(
        tester,
        generateInvite: (String name) async {
          calls++;
          return FmShareInviteResult(
            code: calls == 1 ? '11111' : '22222',
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
          );
        },
      );

      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Alex');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();

      expect(find.text('11111'), findsOneWidget);

      await tester.tap(find.byKey(const Key('fm-share-list-regenerate')));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.text('22222'), findsOneWidget);
      expect(find.text('11111'), findsNothing);
    });
  });

  group('FmShareListSheet — quick share', () {
    Future<void> openWithCode(
      WidgetTester tester, {
      void Function(String code)? onShareText,
      void Function(String code)? onShareWhatsApp,
      void Function(String code)? onCopyCode,
    }) async {
      await _open(
        tester,
        generateInvite: (String name) async =>
            FmShareInviteResult(code: '90210', expiresAt: DateTime.now().add(const Duration(hours: 1))),
        onShareText: onShareText,
        onShareWhatsApp: onShareWhatsApp,
        onCopyCode: onCopyCode,
      );
      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Alex');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();
    }

    testWidgets('has Text/SMS, WhatsApp, and Copy Code (not Copy Link) options', (tester) async {
      await openWithCode(tester);

      expect(find.byKey(const Key('fm-share-list-share-text')), findsOneWidget);
      expect(find.byKey(const Key('fm-share-list-share-whatsapp')), findsOneWidget);
      expect(find.byKey(const Key('fm-share-list-copy-quick')), findsOneWidget);
      expect(find.text('Copy Code'), findsOneWidget);
      expect(find.textContaining('Link'), findsNothing);
    });

    testWidgets('tapping Text invokes onShareText with the code', (tester) async {
      String? captured;
      await openWithCode(tester, onShareText: (String code) => captured = code);

      await tester.tap(find.byKey(const Key('fm-share-list-share-text')));
      await tester.pumpAndSettle();

      expect(captured, '90210');
    });

    testWidgets('tapping WhatsApp invokes onShareWhatsApp with the code', (tester) async {
      String? captured;
      await openWithCode(tester, onShareWhatsApp: (String code) => captured = code);

      await tester.tap(find.byKey(const Key('fm-share-list-share-whatsapp')));
      await tester.pumpAndSettle();

      expect(captured, '90210');
    });

    testWidgets('tapping the code-card Copy button invokes onCopyCode and shows Copied', (tester) async {
      String? captured;
      await openWithCode(tester, onCopyCode: (String code) => captured = code);

      await tester.tap(find.byKey(const Key('fm-share-list-copy')));
      await tester.pumpAndSettle();

      expect(captured, '90210');
      expect(find.text('Copied'), findsOneWidget);
    });
  });

  testWidgets('the owner removes a member from the share sheet after confirming', (tester) async {
    final List<String> removed = <String>[];
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: Scaffold(
        body: FmShareListSheet(
          listName: 'Weekly shop',
          viewerDeviceId: 'me',
          generateInvite: (_) async => throw UnimplementedError(),
          loadCollaborators: () async => <FmCollaboratorPerson>[
            FmCollaboratorPerson(id: 'me', label: 'You', isOwner: true, joinedAt: DateTime(2026)),
            FmCollaboratorPerson(id: 'sam', label: 'Sam', isOwner: false, joinedAt: DateTime(2026)),
          ],
          onRemovePerson: (FmCollaboratorPerson person) async {
            removed.add(person.id);
            return true;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fm-share-list-remove-me')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('fm-share-list-remove-sam')));
    await tester.tap(find.byKey(const Key('fm-share-list-remove-sam')));
    await tester.pumpAndSettle();
    expect(find.text('Remove Sam?'), findsOneWidget);
    await tester.tap(find.text('Yes, Remove Sam'));
    await tester.pumpAndSettle();

    expect(removed, <String>['sam']);
    expect(find.byKey(const Key('fm-share-list-collaborator-sam')), findsNothing);
  });

  group('FmShareListSheet — the members re-read after a removal', () {
    final List<FmCollaboratorPerson> three = <FmCollaboratorPerson>[
      FmCollaboratorPerson(id: 'me', label: 'You', isOwner: true, joinedAt: DateTime(2026)),
      FmCollaboratorPerson(id: 'sam', label: 'Sam', isOwner: false, joinedAt: DateTime(2026)),
      FmCollaboratorPerson(id: 'jordan', label: 'Jordan', isOwner: false, joinedAt: DateTime(2026)),
    ];

    /// Removes Sam; [reread] answers every load after the removal.
    Future<void> removeSam(WidgetTester tester, Future<List<FmCollaboratorPerson>> Function() reread) async {
      bool removed = false;
      await tester.pumpWidget(MaterialApp(
        theme: FmAppTheme.light(),
        home: Scaffold(
          body: FmShareListSheet(
            listName: 'Weekly shop',
            viewerDeviceId: 'me',
            generateInvite: (_) async => throw UnimplementedError(),
            loadCollaborators: () => removed ? reread() : Future<List<FmCollaboratorPerson>>.value(three),
            onRemovePerson: (_) async => removed = true,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('fm-share-list-remove-sam')));
      await tester.tap(find.byKey(const Key('fm-share-list-remove-sam')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes, Remove Sam'));
      await tester.pumpAndSettle();
    }

    testWidgets('nobody is left on show when the household has gone (#152)', (tester) async {
      await removeSam(tester, () async => <FmCollaboratorPerson>[]);

      expect(find.byKey(const Key('fm-share-list-collaborator-sam')), findsNothing);
      expect(find.byKey(const Key('fm-share-list-collaborator-jordan')), findsNothing);
    });

    testWidgets('a stale answer does not bring the removed person back', (tester) async {
      await removeSam(tester, () async => three);

      expect(find.byKey(const Key('fm-share-list-collaborator-sam')), findsNothing);
      expect(find.byKey(const Key('fm-share-list-collaborator-jordan')), findsOneWidget);
    });

    testWidgets('the others stay, with no error, when it fails', (tester) async {
      await removeSam(tester, () async => throw Exception('offline'));

      expect(find.byKey(const Key('fm-share-list-collaborator-sam')), findsNothing);
      expect(find.byKey(const Key('fm-share-list-collaborator-jordan')), findsOneWidget);
      expect(find.byKey(const Key('fm-share-list-collaborators-retry')), findsNothing);
    });
  });

  group('FmShareListSheet — collaborators preview', () {
    testWidgets('shows loaded collaborators honestly (Owner/Member, no fictional access tiers)', (tester) async {
      await _open(
        tester,
        generateInvite: (String name) async =>
            FmShareInviteResult(code: '12345', expiresAt: DateTime.now().add(const Duration(hours: 1))),
      );
      await tester.pumpAndSettle();

      expect(find.text('ACTIVE COLLABORATORS (2)'), findsOneWidget);
      expect(find.text('Priya'), findsOneWidget);
      expect(find.text('Owner (You)'), findsOneWidget);
      expect(find.text('Alex'), findsOneWidget);
      expect(find.text('Joined via invite'), findsOneWidget);
      expect(find.text('Full access'), findsNothing);
      expect(find.text('Can edit'), findsNothing);
    });

    testWidgets('a failing load shows a retry action, not a crash or a stuck spinner', (tester) async {
      int attempts = 0;
      await _open(
        tester,
        generateInvite: (String name) async =>
            FmShareInviteResult(code: '12345', expiresAt: DateTime.now().add(const Duration(hours: 1))),
        loadCollaborators: () async {
          attempts++;
          if (attempts == 1) {
            throw Exception('offline');
          }
          return _people;
        },
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-share-list-collaborators-retry')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(find.byKey(const Key('fm-share-list-collaborators-retry')));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.text('Priya'), findsOneWidget);
    });

    // Bug #11 (2026-09-26 QA pass): "Syncing live" kept showing while the
    // phone was actually offline (confirmed alongside "Could not generate
    // an invite. Check your connection and try again." in the same sheet).
    testWidgets('shows "Syncing live" while online', (tester) async {
      await _open(
        tester,
        generateInvite: (String name) async =>
            FmShareInviteResult(code: '12345', expiresAt: DateTime.now().add(const Duration(hours: 1))),
        isOffline: ValueNotifier<bool>(false),
      );

      expect(find.text('Syncing live'), findsOneWidget);
      expect(find.text('No network connection'), findsNothing);
    });

    testWidgets('shows "No network connection" instead of "Syncing live" while offline', (tester) async {
      await _open(
        tester,
        generateInvite: (String name) async =>
            FmShareInviteResult(code: '12345', expiresAt: DateTime.now().add(const Duration(hours: 1))),
        isOffline: ValueNotifier<bool>(true),
      );

      expect(find.text('Syncing live'), findsNothing);
      expect(find.text('No network connection'), findsOneWidget);
    });
  });

  // Spec 036, FR-001: member ids are random, so the sheet has to use `isYou`.
  testWidgets('marks your own row from isYou and offers no remove on it', (tester) async {
    await _open(
      tester,
      viewerDeviceId: 'my-device',
      generateInvite: (String name) async =>
          FmShareInviteResult(code: '12345', expiresAt: DateTime.now().add(const Duration(hours: 1))),
      loadCollaborators: () async => <FmCollaboratorPerson>[
        FmCollaboratorPerson(id: 'member-1', label: 'Priya', isOwner: true, joinedAt: DateTime(2026, 1, 1)),
        FmCollaboratorPerson(id: 'member-2', label: 'Alex', isOwner: false, isYou: true, joinedAt: DateTime(2026, 2, 1)),
      ],
    );

    expect(find.text('Joined via invite (You)'), findsOneWidget);
    expect(find.byKey(const Key('fm-share-list-remove-member-2')), findsNothing);
  });
}
