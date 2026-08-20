import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Widget _wrap(void Function(BuildContext context) onPressed) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(
      body: Builder(
        builder: (BuildContext context) => Center(
          child: ElevatedButton(
            onPressed: () => onPressed(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('FmConfirmDialog (widget)', () {
    testWidgets('renders title, body, cancel and confirm labels',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: FmAppTheme.dark(),
          home: Scaffold(
            body: FmConfirmDialog(
              title: 'Are you sure?',
              body: 'This list and its items will be deleted.',
              confirmLabel: 'Delete',
              onConfirm: () {},
            ),
          ),
        ),
      );

      expect(find.text('Are you sure?'), findsOneWidget);
      expect(
        find.text('This list and its items will be deleted.'),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('invokes onConfirm when the confirm button is tapped',
        (tester) async {
      int confirmCount = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: FmAppTheme.dark(),
          home: Scaffold(
            body: FmConfirmDialog(
              title: 'Are you sure?',
              body: 'body',
              confirmLabel: 'Delete',
              onConfirm: () => confirmCount++,
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('fm-confirm-dialog-confirm')));
      await tester.pump();

      expect(confirmCount, 1);
    });

    testWidgets('invokes onCancel when the cancel button is tapped',
        (tester) async {
      int cancelCount = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: FmAppTheme.dark(),
          home: Scaffold(
            body: FmConfirmDialog(
              title: 'Are you sure?',
              body: 'body',
              confirmLabel: 'Delete',
              onConfirm: () {},
              onCancel: () => cancelCount++,
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('fm-confirm-dialog-cancel')));
      await tester.pump();

      expect(cancelCount, 1);
    });

    testWidgets('a custom cancelLabel overrides the default "Cancel"',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: FmAppTheme.dark(),
          home: Scaffold(
            body: FmConfirmDialog(
              title: 'Remove this person?',
              body: "They'll lose access to this shopping list.",
              confirmLabel: 'Remove',
              cancelLabel: 'Not now',
              onConfirm: () {},
            ),
          ),
        ),
      );

      expect(find.text('Not now'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
    });
  });

  group('showFmConfirmDialog', () {
    testWidgets('returns true and invokes onConfirm when confirmed',
        (tester) async {
      bool? result;
      await tester.pumpWidget(_wrap((BuildContext context) async {
        result = await showFmConfirmDialog(
          context,
          title: 'Are you sure?',
          body: 'This list and its items will be deleted.',
          confirmLabel: 'Delete',
        );
      }));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Are you sure?'), findsOneWidget);

      await tester.tap(find.byKey(const Key('fm-confirm-dialog-confirm')));
      await tester.pumpAndSettle();

      expect(result, isTrue);
      expect(find.text('Are you sure?'), findsNothing);
    });

    testWidgets('returns false when cancel is tapped', (tester) async {
      bool? result;
      await tester.pumpWidget(_wrap((BuildContext context) async {
        result = await showFmConfirmDialog(
          context,
          title: 'Are you sure?',
          body: 'body',
          confirmLabel: 'Delete',
        );
      }));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('fm-confirm-dialog-cancel')));
      await tester.pumpAndSettle();

      expect(result, isFalse);
    });

    testWidgets('returns false when the backdrop is tapped', (tester) async {
      bool? result;
      await tester.pumpWidget(_wrap((BuildContext context) async {
        result = await showFmConfirmDialog(
          context,
          title: 'Are you sure?',
          body: 'body',
          confirmLabel: 'Delete',
        );
      }));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Tap far from the dialog card, on the modal barrier.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(result, isFalse);
    });

    testWidgets('always renders a danger (red) confirm button',
        (tester) async {
      await tester.pumpWidget(_wrap((BuildContext context) async {
        await showFmConfirmDialog(
          context,
          title: 'Are you sure?',
          body: 'body',
          confirmLabel: 'Delete',
        );
      }));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final Finder confirmButton =
          find.byKey(const Key('fm-confirm-dialog-confirm'));
      final Container container = tester.widget<Container>(
        find
            .descendant(of: confirmButton, matching: find.byType(Container))
            .first,
      );
      final BoxDecoration decoration = container.decoration! as BoxDecoration;
      final FmColorScheme colors = FmColorScheme.dark();
      expect(decoration.color, colors.red);
    });
  });
}
