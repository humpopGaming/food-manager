import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Future<void> _open(
  WidgetTester tester, {
  String currentName = 'Weekly Essentials',
  String? currentColor,
  String? currentTextColor,
  String? currentOutlineColor,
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
  bool premium = false,
  Future<bool> Function()? onLockedTap,
  ValueListenable<FmEditListAlexaView>? alexaView,
  bool expandBadgeColours = true,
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
                currentColor: currentColor,
                currentTextColor: currentTextColor,
                currentOutlineColor: currentOutlineColor,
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
                premium: premium,
                onLockedTap: onLockedTap,
                alexaView: alexaView,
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
  if (expandBadgeColours) {
    await tester.tap(find.byKey(const Key('fm-edit-list-badge-colours-toggle')));
    await tester.pumpAndSettle();
  }
}

void main() {
  group('FmEditListSheet — header', () {
    // Issue #46: no header X; dismissal is scrim tap / swipe / back.
    testWidgets('shows the title, no close button, and a scrim tap discards changes', (tester) async {
      FmEditListResult? saved;
      await _open(tester, onSave: (FmEditListResult r) => saved = r);

      expect(find.text('Edit List Details'), findsOneWidget);
      expect(find.byKey(const Key('fm-edit-list-close')), findsNothing);

      await tester.enterText(find.byKey(const Key('fm-edit-list-name-field')), 'Ignored');
      await tester.tapAt(const Offset(20, 20));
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

  group('FmEditListSheet — badge colours', () {
    testWidgets('are hidden in a collapsible "Badge colours" panel that opens and closes', (tester) async {
      await _open(tester, expandBadgeColours: false);

      expect(find.text('Badge colours'), findsOneWidget);
      expect(find.byKey(const Key('fm-edit-list-swatch-sky-blue')), findsNothing);
      expect(find.text('Background'), findsNothing);

      await tester.tap(find.byKey(const Key('fm-edit-list-badge-colours-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fm-edit-list-swatch-sky-blue')), findsOneWidget);
      expect(find.text('Letters'), findsOneWidget);

      await tester.tap(find.byKey(const Key('fm-edit-list-badge-colours-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fm-edit-list-swatch-sky-blue')), findsNothing);
    });

    testWidgets('a collapsed panel still saves the existing colours', (tester) async {
      FmEditListResult? saved;
      await _open(tester,
          currentColor: 'coral', expandBadgeColours: false, onSave: (FmEditListResult r) => saved = r);

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-save')));
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(saved?.color, 'coral');
    });

    testWidgets('has no emoji picker; the preview shows the list initials', (tester) async {
      await _open(tester, currentName: 'Whole Foods');

      expect(
          find.byWidgetPredicate((Widget w) =>
              w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('fm-edit-list-icon-')),
          findsNothing);
      expect(find.descendant(of: find.byKey(const Key('fm-edit-list-preview')), matching: find.text('WF')),
          findsOneWidget);
    });

    testWidgets('the preview follows the name as it is edited', (tester) async {
      await _open(tester, currentName: 'Whole Foods');

      await tester.enterText(find.byKey(const Key('fm-edit-list-name-field')), 'Lidl');
      await tester.pump();

      expect(
          find.descendant(of: find.byKey(const Key('fm-edit-list-preview')), matching: find.text('L')), findsOneWidget);
    });

    testWidgets('offers 6 background swatches; letters/outline add White and Black; plus Auto and None',
        (tester) async {
      await _open(tester);

      for (final FmListSwatch swatch in fmListSwatches) {
        expect(find.byKey(Key('fm-edit-list-swatch-${swatch.id}')), findsOneWidget);
      }
      for (final FmListSwatch swatch in fmListAccentSwatches) {
        expect(find.byKey(Key('fm-edit-list-text-${swatch.id}')), findsOneWidget);
        expect(find.byKey(Key('fm-edit-list-outline-${swatch.id}')), findsOneWidget);
      }
      expect(find.byKey(const Key('fm-edit-list-swatch-white')), findsNothing);
      expect(find.byKey(const Key('fm-edit-list-swatch-black')), findsNothing);
      expect(find.byKey(const Key('fm-edit-list-text-white')), findsOneWidget);
      expect(find.byKey(const Key('fm-edit-list-outline-black')), findsOneWidget);
      expect(find.byKey(const Key('fm-edit-list-text-auto')), findsOneWidget);
      expect(find.byKey(const Key('fm-edit-list-outline-none')), findsOneWidget);
    });

    testWidgets('defaults save as default background, auto text, no outline', (tester) async {
      FmEditListResult? saved;
      await _open(tester, onSave: (FmEditListResult r) => saved = r);

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-save')));
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(saved?.color, fmDefaultListSwatch.id);
      expect(saved?.textColor, isNull);
      expect(saved?.outlineColor, isNull);
    });

    testWidgets('chosen background, text and outline colours are saved and previewed', (tester) async {
      FmEditListResult? saved;
      await _open(tester, onSave: (FmEditListResult r) => saved = r);

      await tester.tap(find.byKey(const Key('fm-edit-list-swatch-sky-blue')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-text-citrus-amber')));
      await tester.tap(find.byKey(const Key('fm-edit-list-text-citrus-amber')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-outline-coral')));
      await tester.tap(find.byKey(const Key('fm-edit-list-outline-coral')));
      await tester.pump();

      final FmListBadge preview = tester.widget<FmListBadge>(
          find.descendant(of: find.byKey(const Key('fm-edit-list-preview')), matching: find.byType(FmListBadge)));
      expect(preview.color, 'sky-blue');
      expect(preview.textColor, 'citrus-amber');
      expect(preview.outlineColor, 'coral');

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-save')));
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(saved?.color, 'sky-blue');
      expect(saved?.textColor, 'citrus-amber');
      expect(saved?.outlineColor, 'coral');
    });

    testWidgets('a removed background id (dusty-teal) falls back to the default without crashing', (tester) async {
      FmEditListResult? saved;
      await _open(tester, currentColor: 'dusty-teal', onSave: (FmEditListResult r) => saved = r);

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-save')));
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(saved?.color, fmDefaultListSwatch.id);
    });

    testWidgets('saved white/black text and outline ids are kept', (tester) async {
      FmEditListResult? saved;
      await _open(tester,
          currentTextColor: 'white', currentOutlineColor: 'black', onSave: (FmEditListResult r) => saved = r);

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-save')));
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(saved?.textColor, 'white');
      expect(saved?.outlineColor, 'black');
    });

    testWidgets('a saved white/black background falls back to the default selection', (tester) async {
      for (final String id in <String>['white', 'black']) {
        FmEditListResult? saved;
        await _open(tester, currentColor: id, onSave: (FmEditListResult r) => saved = r);

        await tester.ensureVisible(find.byKey(const Key('fm-edit-list-save')));
        await tester.tap(find.byKey(const Key('fm-edit-list-save')));
        await tester.pumpAndSettle();

        expect(saved?.color, fmDefaultListSwatch.id);
      }
    });

    testWidgets('a saved dusty-teal text/outline colour resolves to Auto/None', (tester) async {
      FmEditListResult? saved;
      await _open(tester,
          currentTextColor: 'dusty-teal', currentOutlineColor: 'dusty-teal', onSave: (FmEditListResult r) => saved = r);

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-save')));
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(saved?.textColor, isNull);
      expect(saved?.outlineColor, isNull);
    });

    testWidgets('Auto and None clear previously saved text and outline colours', (tester) async {
      FmEditListResult? saved;
      await _open(tester,
          currentTextColor: 'coral', currentOutlineColor: 'sky-blue', onSave: (FmEditListResult r) => saved = r);

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-text-auto')));
      await tester.tap(find.byKey(const Key('fm-edit-list-text-auto')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-outline-none')));
      await tester.tap(find.byKey(const Key('fm-edit-list-outline-none')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-save')));
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(saved?.textColor, isNull);
      expect(saved?.outlineColor, isNull);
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

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      await tester.tap(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      await tester.pump();

      expect(connect, isTrue);
    });

    testWidgets('thisList: toggle is on, turning it off calls onStopUsingThisListForAlexa (owner only)',
        (tester) async {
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

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-alexa-toggle')));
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

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      await tester.tap(find.byKey(const Key('fm-edit-list-alexa-toggle')));
      await tester.pump();

      expect(used, isTrue);
    });

    testWidgets('offline + not connected shows a "No network connection" caption', (tester) async {
      await _open(tester, alexaState: FmEditListAlexaState.notConnected, offline: true);

      expect(find.text('No network connection'), findsOneWidget);
    });
  });

  group('FmEditListSheet — Alexa card follows live state', () {
    const Key toggleKey = Key('fm-edit-list-alexa-toggle');

    testWidgets('turning the toggle on flips it and shows the new state once the caller reports it', (tester) async {
      final ValueNotifier<FmEditListAlexaView> view = ValueNotifier<FmEditListAlexaView>(
        const FmEditListAlexaView(state: FmEditListAlexaState.noListChosen),
      );
      addTearDown(view.dispose);
      await _open(
        tester,
        alexaView: view,
        onUseThisListForAlexa: () => view.value = const FmEditListAlexaView(
          state: FmEditListAlexaState.thisList,
          email: 'alice@example.com',
        ),
      );
      expect(tester.widget<Switch>(find.byKey(toggleKey)).value, isFalse);
      expect(find.text('Connected — not yet chosen as your Alexa list.'), findsOneWidget);

      await tester.ensureVisible(find.byKey(toggleKey));
      await tester.tap(find.byKey(toggleKey));
      await tester.pump();

      expect(tester.widget<Switch>(find.byKey(toggleKey)).value, isTrue);
      expect(find.text('Synced via alice@example.com.'), findsOneWidget);
    });

    testWidgets('while the caller is working, the switch is disabled and shows progress', (tester) async {
      final ValueNotifier<FmEditListAlexaView> view = ValueNotifier<FmEditListAlexaView>(
        const FmEditListAlexaView(state: FmEditListAlexaState.noListChosen),
      );
      addTearDown(view.dispose);
      await _open(tester, alexaView: view);
      expect(tester.widget<Switch>(find.byKey(toggleKey)).onChanged, isNotNull);
      expect(find.byKey(const Key('fm-edit-list-alexa-busy')), findsNothing);

      view.value = const FmEditListAlexaView(state: FmEditListAlexaState.noListChosen, busy: true);
      await tester.pump();

      expect(tester.widget<Switch>(find.byKey(toggleKey)).onChanged, isNull);
      expect(find.byKey(const Key('fm-edit-list-alexa-busy')), findsOneWidget);
    });

    testWidgets('a failure is shown inside the sheet (a snackbar would sit behind it) and the switch stays off',
        (tester) async {
      final ValueNotifier<FmEditListAlexaView> view = ValueNotifier<FmEditListAlexaView>(
        const FmEditListAlexaView(state: FmEditListAlexaState.noListChosen),
      );
      addTearDown(view.dispose);
      await _open(
        tester,
        alexaView: view,
        onUseThisListForAlexa: () => view.value = const FmEditListAlexaView(
          state: FmEditListAlexaState.noListChosen,
          errorMessage: "Couldn't use this list for Alexa. Try again.",
        ),
      );

      await tester.ensureVisible(find.byKey(toggleKey));
      await tester.tap(find.byKey(toggleKey));
      await tester.pump();

      expect(find.byKey(const Key('fm-edit-list-alexa-error')), findsOneWidget);
      expect(find.text("Couldn't use this list for Alexa. Try again."), findsOneWidget);
      expect(tester.widget<Switch>(find.byKey(toggleKey)).value, isFalse);
    });
  });

  group('FmEditListSheet — delete zone', () {
    testWidgets('collapsed by default; opening it shows the inline warning, Cancel collapses it again', (tester) async {
      await _open(tester);

      expect(find.byKey(const Key('fm-edit-list-delete-zone')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-delete-open')));
      await tester.tap(find.byKey(const Key('fm-edit-list-delete-open')));
      await tester.pump();

      expect(find.byKey(const Key('fm-edit-list-delete-zone')), findsOneWidget);
      expect(find.textContaining("Delete 'Weekly Essentials'?"), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-delete-cancel')));
      await tester.tap(find.byKey(const Key('fm-edit-list-delete-cancel')));
      await tester.pump();

      expect(find.byKey(const Key('fm-edit-list-delete-zone')), findsNothing);
    });

    testWidgets('Delete Forever closes the sheet and invokes onDelete, not onSave', (tester) async {
      FmEditListResult? saved;
      bool deleted = false;
      await _open(tester, onSave: (FmEditListResult r) => saved = r, onDelete: () => deleted = true);

      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-delete-open')));
      await tester.tap(find.byKey(const Key('fm-edit-list-delete-open')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-delete-confirm')));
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
    testWidgets('Save List Changes commits the trimmed name and colour', (tester) async {
      FmEditListResult? saved;
      await _open(tester, currentName: 'Weekly Essentials', onSave: (FmEditListResult r) => saved = r);

      await tester.enterText(find.byKey(const Key('fm-edit-list-name-field')), '  Weekly Shop  ');
      await tester.tap(find.byKey(const Key('fm-edit-list-swatch-lavender-berry')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('fm-edit-list-save')));
      await tester.tap(find.byKey(const Key('fm-edit-list-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-edit-list-sheet')), findsNothing);
      expect(saved?.name, 'Weekly Shop');
      expect(saved?.color, 'lavender-berry');
    });
  });

  group('FmEditListSheet — Premium colours (P2)', () {
    final String first = fmPremiumListSwatches.first.id;
    final Finder more = find.byKey(const Key('fm-edit-list-swatch-more'));
    final Finder save = find.byKey(const Key('fm-edit-list-save'));

    testWidgets('free: Premium colours are hidden and one More colours button is shown', (tester) async {
      await _open(tester);

      expect(more, findsOneWidget);
      expect(find.textContaining('+${fmPremiumListSwatches.length} More'), findsOneWidget);
      expect(find.byIcon(Icons.lock), findsNothing);
      for (final String prefix in <String>['swatch', 'text', 'outline']) {
        expect(find.byKey(Key('fm-edit-list-$prefix-$first')), findsNothing);
      }
      for (final FmListSwatch swatch in fmListSwatches) {
        expect(find.byKey(Key('fm-edit-list-swatch-${swatch.id}')), findsOneWidget);
      }
    });

    testWidgets('free: tapping More colours calls onLockedTap and does not change the colour', (tester) async {
      int taps = 0;
      FmEditListResult? saved;
      await _open(
        tester,
        currentColor: 'coral',
        onLockedTap: () async {
          taps++;
          return false;
        },
        onSave: (FmEditListResult r) => saved = r,
      );

      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pump();
      expect(taps, 1);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved?.color, 'coral');
    });

    testWidgets('free: subscribing from More colours shows the Premium colours in all three rows', (tester) async {
      await _open(tester, onLockedTap: () async => true);

      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();

      expect(more, findsNothing);
      for (final String prefix in <String>['swatch', 'text', 'outline']) {
        expect(find.byKey(Key('fm-edit-list-$prefix-$first')), findsOneWidget);
      }
    });

    testWidgets('premium: a Premium colour can be chosen for background, letters and outline and is saved', (
      tester,
    ) async {
      FmEditListResult? saved;
      await _open(tester, premium: true, onSave: (FmEditListResult r) => saved = r);

      expect(more, findsNothing);
      final Map<String, String> picks = <String, String>{
        'swatch': first,
        'text': fmPremiumListSwatches[1].id,
        'outline': fmPremiumListSwatches[2].id,
      };
      for (final MapEntry<String, String> e in picks.entries) {
        final Finder swatch = find.byKey(Key('fm-edit-list-${e.key}-${e.value}'));
        await tester.ensureVisible(swatch);
        await tester.tap(swatch);
      }
      await tester.pump();
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(saved?.color, first);
      expect(saved?.textColor, fmPremiumListSwatches[1].id);
      expect(saved?.outlineColor, fmPremiumListSwatches[2].id);
    });

    testWidgets('lapsed: a list saved with a Premium colour keeps it selected and on save', (tester) async {
      FmEditListResult? saved;
      await _open(tester, currentColor: first, onSave: (FmEditListResult r) => saved = r);

      expect(find.byKey(Key('fm-edit-list-swatch-$first')), findsOneWidget);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved?.color, first);
    });
  });
}
