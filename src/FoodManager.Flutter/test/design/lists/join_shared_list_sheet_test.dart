import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Future<void> _open(
  WidgetTester tester, {
  required Future<void> Function(String code) onSubmit,
  String Function(Object error)? errorMessage,
  String? initialCode,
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
                builder: (_) => FmJoinSharedListSheet(
                  onSubmit: onSubmit,
                  errorMessage: errorMessage,
                  initialCode: initialCode,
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

Finder _field(int i) => find.byKey(Key('fm-join-shared-list-field-$i'));
Finder _box(int i) => find.byKey(Key('fm-join-shared-list-box-$i'));

void main() {
  group('FmJoinSharedListSheet — anatomy', () {
    testWidgets('renders title, helper text, 5 digit boxes and a Join button', (tester) async {
      await _open(tester, onSubmit: (_) async {});

      expect(find.text('Accept shared list'), findsOneWidget);
      expect(
        find.textContaining('Enter the 5-digit code'),
        findsOneWidget,
      );
      for (int i = 0; i < 5; i++) {
        expect(_box(i), findsOneWidget);
      }
      expect(find.byKey(const Key('fm-join-shared-list-button')), findsOneWidget);
    });

    testWidgets('Join button starts disabled (no digits entered)', (tester) async {
      await _open(tester, onSubmit: (_) async {});

      final InkWell inkWell = tester.widget<InkWell>(
        find.descendant(
          of: find.byKey(const Key('fm-join-shared-list-button')),
          matching: find.byType(InkWell),
        ),
      );
      expect(inkWell.onTap, isNull);
    });
  });

  group('FmJoinSharedListSheet — auto-advance', () {
    testWidgets('typing a digit moves focus to the next box', (tester) async {
      await _open(tester, onSubmit: (_) async {});

      await tester.enterText(_field(0), '4');
      await tester.pump();

      final TextField field1 = tester.widget<TextField>(_field(1));
      expect(field1.focusNode!.hasFocus, isTrue);
    });

    testWidgets('typing all 5 digits one box at a time fills every box', (tester) async {
      await _open(tester, onSubmit: (_) async {});

      const List<String> digits = <String>['4', '8', '2', '1', '3'];
      for (int i = 0; i < 5; i++) {
        await tester.enterText(_field(i), digits[i]);
        await tester.pump();
      }

      for (int i = 0; i < 5; i++) {
        final TextField field = tester.widget<TextField>(_field(i));
        expect(field.controller!.text, digits[i]);
      }
    });
  });

  group('FmJoinSharedListSheet — backspace-to-previous', () {
    testWidgets('backspace on an empty box moves focus back and clears the previous box', (tester) async {
      await _open(tester, onSubmit: (_) async {});

      await tester.enterText(_field(0), '4');
      await tester.pump();
      // Focus is now on box 1, which is empty. Backspace should jump back
      // to box 0 and clear it.
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();

      final TextField field0 = tester.widget<TextField>(_field(0));
      expect(field0.focusNode!.hasFocus, isTrue);
      expect(field0.controller!.text, isEmpty);
    });
  });

  group('FmJoinSharedListSheet — paste', () {
    testWidgets('pasting a 5-digit string into one box fills all 5 boxes', (tester) async {
      await _open(tester, onSubmit: (_) async {});

      await tester.enterText(_field(0), '48213');
      await tester.pump();

      const List<String> digits = <String>['4', '8', '2', '1', '3'];
      for (int i = 0; i < 5; i++) {
        final TextField field = tester.widget<TextField>(_field(i));
        expect(field.controller!.text, digits[i]);
      }
    });

    testWidgets('pasting a 3-digit string fills the first 3 boxes and clears the rest', (tester) async {
      await _open(tester, onSubmit: (_) async {});

      // Pre-fill everything, then paste a shorter string — it should reset,
      // not merge (matches the prototype's onJoinDigitPaste behavior).
      await tester.enterText(_field(4), '9');
      await tester.pump();
      await tester.enterText(_field(0), '482');
      await tester.pump();

      const List<String> expected = <String>['4', '8', '2', '', ''];
      for (int i = 0; i < 5; i++) {
        final TextField field = tester.widget<TextField>(_field(i));
        expect(field.controller!.text, expected[i]);
      }
    });

    testWidgets(
        'retyping over an already-filled box replaces just that digit, '
        'without wiping the other boxes (2026-08-15 regression)',
        (tester) async {
      await _open(tester, onSubmit: (_) async {});

      // Fill all 5 boxes one at a time, as real typing does.
      const List<String> original = <String>['4', '8', '2', '1', '3'];
      for (int i = 0; i < 5; i++) {
        await tester.enterText(_field(i), original[i]);
        await tester.pump();
      }

      // Retype over box 2 without clearing first — the field's existing '2'
      // plus the newly typed '9' arrives as a single 2-character onChanged
      // ('29'), which an earlier version mistook for a 5-digit paste and
      // wiped every other box.
      await tester.enterText(_field(2), '29');
      await tester.pump();

      const List<String> expected = <String>['4', '8', '9', '1', '3'];
      for (int i = 0; i < 5; i++) {
        final TextField field = tester.widget<TextField>(_field(i));
        expect(field.controller!.text, expected[i], reason: 'box $i');
      }
    });
  });

  group('FmJoinSharedListSheet — join button gating', () {
    testWidgets('Join button enables only once all 5 digits are present', (tester) async {
      await _open(tester, onSubmit: (_) async {});

      await tester.enterText(_field(0), '4821');
      await tester.pump();
      InkWell inkWell = tester.widget<InkWell>(
        find.descendant(
          of: find.byKey(const Key('fm-join-shared-list-button')),
          matching: find.byType(InkWell),
        ),
      );
      // '4821' pasted into box 0 only fills 4 boxes.
      expect(inkWell.onTap, isNull);

      await tester.enterText(_field(0), '48213');
      await tester.pump();
      inkWell = tester.widget<InkWell>(
        find.descendant(
          of: find.byKey(const Key('fm-join-shared-list-button')),
          matching: find.byType(InkWell),
        ),
      );
      expect(inkWell.onTap, isNotNull);
    });
  });

  group('FmJoinSharedListSheet — submit flow', () {
    testWidgets('tapping Join with all 5 digits calls onSubmit with the full code', (tester) async {
      String? submittedCode;
      await _open(
        tester,
        onSubmit: (String code) async {
          submittedCode = code;
        },
      );

      await tester.enterText(_field(0), '48213');
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-join-shared-list-button')));
      await tester.pumpAndSettle();

      expect(submittedCode, '48213');
      expect(find.textContaining("joined the shared list"), findsOneWidget);
    });

    testWidgets('a thrown error is shown via the errorMessage builder', (tester) async {
      await _open(
        tester,
        onSubmit: (String code) async => throw Exception('nope'),
        errorMessage: (Object error) => 'That code has expired.',
      );

      await tester.enterText(_field(0), '48213');
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-join-shared-list-button')));
      await tester.pumpAndSettle();

      expect(find.text('That code has expired.'), findsOneWidget);
    });

    testWidgets('editing a box again clears a previous error', (tester) async {
      await _open(
        tester,
        onSubmit: (String code) async => throw Exception('nope'),
        errorMessage: (Object error) => 'That code has expired.',
      );

      await tester.enterText(_field(0), '48213');
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-join-shared-list-button')));
      await tester.pumpAndSettle();
      expect(find.text('That code has expired.'), findsOneWidget);

      await tester.enterText(_field(0), '9');
      await tester.pump();

      expect(find.text('That code has expired.'), findsNothing);
    });
  });

  group('FmJoinSharedListSheet — dismissal', () {
    testWidgets('Done closes the sheet', (tester) async {
      await _open(tester, onSubmit: (_) async {});

      expect(find.byKey(const Key('fm-join-shared-list-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('fm-join-shared-list-done')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-join-shared-list-sheet')), findsNothing);
    });
  });

  group('FmJoinSharedListSheet — join button contrast', () {
    test(
        'enabled-button label clears WCAG AA small-text contrast (4.5:1) '
        'against yellow in BOTH themes', () {
      // Regression test (2026-08-15 critic finding, surfaced via the
      // voice-assistant toggle button but equally present here): the
      // button label previously used `checkGlyph`, which measured
      // ~3.25:1 as small text against light-theme yellow — under WCAG
      // AA's 4.5:1 bar. Fixed to `textOnAccent`.
      for (final FmColorScheme colors in [
        FmColorScheme.dark(),
        FmColorScheme.light(),
      ]) {
        final la = colors.textOnAccent.computeLuminance();
        final lb = colors.yellow.computeLuminance();
        final lighter = la > lb ? la : lb;
        final darker = la > lb ? lb : la;
        final ratio = (lighter + 0.05) / (darker + 0.05);
        expect(ratio, greaterThanOrEqualTo(4.5));
      }
    });
  });

  // Open-testing feedback: an invite link opens this sheet with the code already filled in, so the
  // person only has to tap Join.
  group('FmJoinSharedListSheet — opened from an invite link', () {
    testWidgets('shows the code filled in and joins with it on Join', (tester) async {
      String? submitted;
      await _open(tester, onSubmit: (String code) async => submitted = code, initialCode: '04217');

      for (int i = 0; i < 5; i++) {
        expect(tester.widget<TextField>(_field(i)).controller!.text, '04217'[i]);
      }
      await tester.tap(find.byKey(const Key('fm-join-shared-list-button')));
      await tester.pumpAndSettle();
      expect(submitted, '04217');
    });

    testWidgets('ignores a malformed initial code', (tester) async {
      await _open(tester, onSubmit: (_) async {}, initialCode: '12');
      for (int i = 0; i < 5; i++) {
        expect(tester.widget<TextField>(_field(i)).controller!.text, isEmpty);
      }
    });
  });
}
