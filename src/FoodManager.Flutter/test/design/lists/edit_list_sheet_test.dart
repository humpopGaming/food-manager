import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Future<void> _open(
  WidgetTester tester, {
  String currentName = 'Weekly Essentials',
  String? currentIcon,
  String? currentColor,
  bool isOwner = true,
  FmEditListAlexaState alexaState = FmEditListAlexaState.notConnected,
  String? alexaEmail,
  String? otherListName,
  bool offline = false,
  ValueChanged<FmEditListResult>? onSave,
  VoidCallback? onDuplicate,
  VoidCallback? onDelete,
  VoidCallback? onShare,
  VoidCallback? onConnectToAlexa,
  VoidCallback? onUseThisListForAlexa,
  VoidCallback? onStopUsingThisListForAlexa,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: FmAppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: ElevatedButton(
              onPressed: () => showFmEditListSheet(
                context,
                currentName: currentName,
                currentIcon: currentIcon,
                currentColor: currentColor,
                isOwner: isOwner,
                alexaState: alexaState,
                alexaEmail: alexaEmail,
                otherListName: otherListName,
                offline: offline,
                onSave: onSave ?? (FmEditListResult r) {},
                onDuplicate: onDuplicate ?? () {},
                onDelete: onDelete ?? () {},
                onShare: onShare,
                onConnectToAlexa: onConnectToAlexa,
                onUseThisListForAlexa: onUseThisListForAlexa,
                onStopUsingThisListForAlexa: onStopUsingThisListForAlexa,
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
  group('FmEditListSheet — header', () {
    testWidgets('shows the title and a close button that discards changes', (tester) async {
      FmEditListResult? saved;
      await _open(tester, onSave: (FmEditListResult r) => saved = r);

      expect(find.text('Edit List Details'), findsOneWidget);
      expect(find.byKey(const Key('fm-edit-list-close')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('fm-edit-list-name-field')), 'Ignored');
      await tester.tap(find.byKey(const Key('fm-edit-list-close')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-edit-list-sheet')), findsNothing);
      expect(saved, isNull);
    });
  });

  group('FmEditListSheet — name field', () {
    testWidgets('pre-fills the current name; Save disabled when cleared', (tester) async {
      await _open(tester, currentName: 'Dairy Run');

      // Shown both in the header subtitle and the name field itself.
      expect(find.text('Dairy Run'), findsNWidgets(2));
      final Finder save = find.byKey(const Key('fm-edit-list-save'));
      expect(tester.widget<InkWell>(save).onTap, isNotNull);

      await tester.enterText(find.byKey(const Key('fm-edit-list-name-field')), '');
      await tester.pump();

      expect(tester.widget<InkWell>(save).onTap, isNull);
    });
  });

  group('FmEditListSheet — icon and color', () {
    testWidgets('tapping an icon and a swatch is reflected in the saved result', (tester) async {
      FmEditListResult? saved;
      await _open(tester, onSave: (FmEditListResult r) => saved = r);

      await tester.tap(find.byKey(const Key('fm-edit-list-icon-🍏')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-edit-list-swatch-sky-blue')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(saved?.icon, '🍏');
      expect(saved?.color, 'sky-blue');
    });
  });

  group('FmEditListSheet — quick actions', () {
    testWidgets('Duplicate List closes the sheet and invokes onDuplicate', (tester) async {
      bool duplicated = false;
      await _open(tester, onDuplicate: () => duplicated = true);

      await tester.tap(find.byKey(const Key('fm-edit-list-duplicate')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-edit-list-sheet')), findsNothing);
      expect(duplicated, isTrue);
    });

    testWidgets('Share & Invite closes the sheet and invokes onShare when owner', (tester) async {
      bool shared = false;
      await _open(tester, isOwner: true, onShare: () => shared = true);

      expect(find.byKey(const Key('fm-edit-list-share')), findsOneWidget);
      await tester.tap(find.byKey(const Key('fm-edit-list-share')));
      await tester.pumpAndSettle();

      expect(shared, isTrue);
    });

    testWidgets('Share & Invite is hidden for a non-owner', (tester) async {
      await _open(tester, isOwner: false, onShare: null);

      expect(find.byKey(const Key('fm-edit-list-share')), findsNothing);
      expect(find.byKey(const Key('fm-edit-list-duplicate')), findsOneWidget);
    });
  });

  group('FmEditListSheet — Alexa toggle', () {
    testWidgets('notConnected: toggle is off, tapping it calls onConnectToAlexa', (tester) async {
      bool connect = false;
      await _open(tester, alexaState: FmEditListAlexaState.notConnected, onConnectToAlexa: () => connect = true);

      final Switch toggle = tester.widget(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      expect(toggle.value, isFalse);

      await tester.tap(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      await tester.pump();

      expect(connect, isTrue);
    });

    testWidgets('thisList: toggle is on, turning it off calls onStopUsingThisListForAlexa (owner only)', (tester) async {
      bool stopped = false;
      await _open(
        tester,
        isOwner: true,
        alexaState: FmEditListAlexaState.thisList,
        alexaEmail: 'alice@example.com',
        onStopUsingThisListForAlexa: () => stopped = true,
      );

      final Switch toggle = tester.widget(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      expect(toggle.value, isTrue);

      await tester.tap(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      await tester.pump();

      expect(stopped, isTrue);
    });

    testWidgets('otherList: toggle is off and disabled for a non-owner', (tester) async {
      await _open(
        tester,
        isOwner: false,
        alexaState: FmEditListAlexaState.otherList,
        otherListName: 'Weekly Shop',
      );

      expect(find.textContaining('Weekly Shop'), findsOneWidget);
      final Switch toggle = tester.widget(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      expect(toggle.value, isFalse);
      expect(toggle.onChanged, isNull);
    });

    testWidgets('otherList: owner turning the toggle on calls onUseThisListForAlexa', (tester) async {
      bool used = false;
      await _open(
        tester,
        isOwner: true,
        alexaState: FmEditListAlexaState.otherList,
        otherListName: 'Weekly Shop',
        onUseThisListForAlexa: () => used = true,
      );

      await tester.tap(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      await tester.pump();

      expect(used, isTrue);
    });

    testWidgets('offline + not connected shows a "No network connection" caption', (tester) async {
      await _open(tester, alexaState: FmEditListAlexaState.notConnected, offline: true);

      expect(find.text('No network connection'), findsOneWidget);
    });
  });

  group('FmEditListSheet — delete zone', () {
    testWidgets('collapsed by default; opening it shows the inline warning, Cancel collapses it again', (tester) async {
      await _open(tester);

      expect(find.byKey(const Key('fm-edit-list-delete-zone')), findsNothing);
      await tester.tap(find.byKey(const Key('fm-edit-list-delete-open')));
      await tester.pump();

      expect(find.byKey(const Key('fm-edit-list-delete-zone')), findsOneWidget);
      expect(find.textContaining("Delete 'Weekly Essentials'?"), findsOneWidget);

      await tester.tap(find.byKey(const Key('fm-edit-list-delete-cancel')));
      await tester.pump();

      expect(find.byKey(const Key('fm-edit-list-delete-zone')), findsNothing);
    });

    testWidgets('Delete Forever closes the sheet and invokes onDelete, not onSave', (tester) async {
      FmEditListResult? saved;
      bool deleted = false;
      await _open(tester, onSave: (FmEditListResult r) => saved = r, onDelete: () => deleted = true);

      await tester.tap(find.byKey(const Key('fm-edit-list-delete-open')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-edit-list-delete-confirm')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-edit-list-sheet')), findsNothing);
      expect(deleted, isTrue);
      expect(saved, isNull);
    });

    testWidgets('hidden entirely for a non-owner', (tester) async {
      await _open(tester, isOwner: false);

      expect(find.byKey(const Key('fm-edit-list-delete-open')), findsNothing);
    });
  });

  group('FmEditListSheet — Save', () {
    testWidgets('Save List Changes commits the trimmed name, icon, and color', (tester) async {
      FmEditListResult? saved;
      await _open(tester, currentName: 'Weekly Essentials', onSave: (FmEditListResult r) => saved = r);

      await tester.enterText(find.byKey(const Key('fm-edit-list-name-field')), '  Weekly Shop  ');
      await tester.tap(find.byKey(const Key('fm-edit-list-icon-🧊')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-edit-list-swatch-dusty-teal')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-edit-list-sheet')), findsNothing);
      expect(saved?.name, 'Weekly Shop');
      expect(saved?.icon, '🧊');
      expect(saved?.color, 'dusty-teal');
    });
  });
}
