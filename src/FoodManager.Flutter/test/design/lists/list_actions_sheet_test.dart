import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Future<void> _open(
  WidgetTester tester, {
  required bool isOwner,
  Future<void> Function(String name)? onRename,
  Future<void> Function(FmDuplicateListOption option)? onDuplicate,
  VoidCallback? onShare,
  VoidCallback? onDelete,
  VoidCallback? onLeave,
  String? voiceAssistanceLabel,
  VoidCallback? onVoiceAssistance,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: FmAppTheme.dark(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: ElevatedButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                backgroundColor: Colors.transparent,
                isScrollControlled: true,
                builder: (_) => FmListActionsSheet(
                  currentName: 'Whole foods',
                  isOwner: isOwner,
                  onRename: onRename ?? (String name) async {},
                  onDuplicate: onDuplicate ?? (FmDuplicateListOption option) async {},
                  onShare: onShare,
                  onDelete: onDelete,
                  onLeave: onLeave,
                  voiceAssistanceLabel: voiceAssistanceLabel,
                  onVoiceAssistance: onVoiceAssistance,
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
  group('FmListActionsSheet — owner-conditional row visibility', () {
    testWidgets(
        'owner view shows Share/Duplicate/Delete/Voice, hides Leave',
        (tester) async {
      await _open(
        tester,
        isOwner: true,
        onDelete: () {},
        onLeave: () {},
        voiceAssistanceLabel: 'Set as Alexa voice list',
      );

      expect(find.byKey(const Key('fm-list-actions-share')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-duplicate')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-delete')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-voice')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-leave')), findsNothing);
    });

    testWidgets(
        'non-owner (shared-to-me) view shows only Duplicate + Leave',
        (tester) async {
      await _open(
        tester,
        isOwner: false,
        onDelete: () {},
        onLeave: () {},
        voiceAssistanceLabel: 'Set as Alexa voice list',
      );

      expect(find.byKey(const Key('fm-list-actions-duplicate')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-leave')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-share')), findsNothing);
      expect(find.byKey(const Key('fm-list-actions-delete')), findsNothing);
      expect(find.byKey(const Key('fm-list-actions-voice')), findsNothing);
    });

    testWidgets('Leave row hidden for a non-owner when onLeave is null (no backend yet)',
        (tester) async {
      await _open(tester, isOwner: false);

      expect(find.byKey(const Key('fm-list-actions-leave')), findsNothing);
      expect(find.byKey(const Key('fm-list-actions-duplicate')), findsOneWidget);
    });

    testWidgets('Voice row hidden for an owner when voiceAssistanceLabel is null',
        (tester) async {
      await _open(tester, isOwner: true);

      expect(find.byKey(const Key('fm-list-actions-voice')), findsNothing);
    });
  });

  group('FmListActionsSheet — rename', () {
    testWidgets('renders the current name in the name field', (tester) async {
      await _open(tester, isOwner: true);

      final TextField field = tester.widget<TextField>(
        find.byKey(const Key('fm-list-actions-name-field')),
      );
      expect(field.controller!.text, 'Whole foods');
    });

    testWidgets(
        'Done passes the field text straight through to onRename '
        '(no client-side trim — the caller/service owns validation, '
        'matching ListRepository.rename) and closes the sheet',
        (tester) async {
      String? committed;
      await _open(
        tester,
        isOwner: true,
        onRename: (String name) async => committed = name,
      );

      await tester.enterText(
        find.byKey(const Key('fm-list-actions-name-field')),
        'Groceries',
      );
      await tester.tap(find.byKey(const Key('fm-list-actions-done')));
      await tester.pumpAndSettle();

      expect(committed, 'Groceries');
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsNothing);
    });

    testWidgets(
        'Done on an empty name still calls onRename (validation is the '
        "caller's responsibility, matching ListRepository.rename) and, "
        'when it throws ArgumentError, shows an error without closing',
        (tester) async {
      var renameCalled = false;
      await _open(
        tester,
        isOwner: true,
        onRename: (String name) async {
          renameCalled = true;
          throw ArgumentError('List name must not be empty.');
        },
      );

      await tester.enterText(
        find.byKey(const Key('fm-list-actions-name-field')),
        '   ',
      );
      await tester.tap(find.byKey(const Key('fm-list-actions-done')));
      await tester.pumpAndSettle();

      expect(renameCalled, isTrue);
      expect(find.text('Name cannot be empty.'), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsOneWidget);
    });
  });

  group('FmListActionsSheet — duplicate sub-panel', () {
    testWidgets('tapping Duplicate list opens the nested sub-panel',
        (tester) async {
      await _open(tester, isOwner: true);

      await tester.tap(find.byKey(const Key('fm-list-actions-duplicate')));
      await tester.pumpAndSettle();

      expect(find.text('Duplicate list'), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-duplicate-whole')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-duplicate-unpurchased')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-duplicate-purchased')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-duplicate-empty')), findsOneWidget);
      // Main-panel-only content is gone.
      expect(find.byKey(const Key('fm-list-actions-name-field')), findsNothing);
    });

    testWidgets('back navigates from the sub-panel to the main panel '
        'within the same sheet (no new route)', (tester) async {
      await _open(tester, isOwner: true);

      await tester.tap(find.byKey(const Key('fm-list-actions-duplicate')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsOneWidget);

      await tester.tap(find.byKey(const Key('fm-list-actions-duplicate-back')));
      await tester.pumpAndSettle();

      // Still the same sheet instance — no route was pushed/popped.
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-name-field')), findsOneWidget);
      expect(find.byKey(const Key('fm-list-actions-duplicate-whole')), findsNothing);
    });

    testWidgets('selecting a mode invokes onDuplicate and closes the whole sheet',
        (tester) async {
      FmDuplicateListOption? chosen;
      await _open(
        tester,
        isOwner: true,
        onDuplicate: (FmDuplicateListOption option) async => chosen = option,
      );

      await tester.tap(find.byKey(const Key('fm-list-actions-duplicate')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-list-actions-duplicate-unpurchased')));
      await tester.pumpAndSettle();

      expect(chosen, FmDuplicateListOption.unpurchased);
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsNothing);
    });
  });

  group('FmListActionsSheet — share/delete/leave/voice', () {
    testWidgets('Share list invokes onShare and closes the sheet',
        (tester) async {
      var shareCount = 0;
      await _open(tester, isOwner: true, onShare: () => shareCount++);

      await tester.tap(find.byKey(const Key('fm-list-actions-share')));
      await tester.pumpAndSettle();

      expect(shareCount, 1);
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsNothing);
    });

    testWidgets('Delete list invokes onDelete and closes the sheet',
        (tester) async {
      var deleteCount = 0;
      await _open(tester, isOwner: true, onDelete: () => deleteCount++);

      await tester.tap(find.byKey(const Key('fm-list-actions-delete')));
      await tester.pumpAndSettle();

      expect(deleteCount, 1);
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsNothing);
    });

    testWidgets('Leave list invokes onLeave and closes the sheet',
        (tester) async {
      var leaveCount = 0;
      await _open(tester, isOwner: false, onLeave: () => leaveCount++);

      await tester.tap(find.byKey(const Key('fm-list-actions-leave')));
      await tester.pumpAndSettle();

      expect(leaveCount, 1);
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsNothing);
    });

    testWidgets('Voice assistance invokes onVoiceAssistance and closes the sheet',
        (tester) async {
      var voiceCount = 0;
      await _open(
        tester,
        isOwner: true,
        voiceAssistanceLabel: 'Set as Alexa voice list',
        onVoiceAssistance: () => voiceCount++,
      );

      await tester.tap(find.byKey(const Key('fm-list-actions-voice')));
      await tester.pumpAndSettle();

      expect(voiceCount, 1);
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsNothing);
    });
  });

  group('FmListActionsSheet — drag-to-dismiss (composed from FmBottomSheet)',
      () {
    testWidgets('dragging the handle past the threshold dismisses the sheet',
        (tester) async {
      await _open(tester, isOwner: true);
      expect(find.byKey(const Key('fm-list-actions-sheet')), findsOneWidget);

      await tester.drag(
        find.byKey(const Key('fm-bottom-sheet-handle')),
        const Offset(0, 120),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-list-actions-sheet')), findsNothing);
    });
  });

  group('FmListActionsSheet — realistic device widths (regression)', () {
    // flutter test's default 800x600 surface is wider than any phone, so it
    // never caught a RenderFlex overflow on the long "Unlink Alexa voice
    // list" label — a real critic-caught regression (2026-08-15). These
    // pump at actual Android widths to guard against that class of bug.
    for (final double width in <double>[360, 412]) {
      testWidgets(
          'no overflow at ${width}dp with a long voice-assistance label',
          (tester) async {
        final FlutterExceptionHandler? previousOnError = FlutterError.onError;
        final List<FlutterErrorDetails> errors = <FlutterErrorDetails>[];
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = previousOnError);

        await tester.binding.setSurfaceSize(Size(width, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await _open(
          tester,
          isOwner: true,
          onDelete: () {},
          voiceAssistanceLabel: 'Unlink Alexa voice list',
          onVoiceAssistance: () {},
        );

        expect(errors, isEmpty, reason: 'expected no RenderFlex overflow');
      });
    }
  });
}
