import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

double _channelLuminance(double c) {
  final double normalized = c / 255;
  return normalized <= 0.03928
      ? normalized / 12.92
      : math.pow((normalized + 0.055) / 1.055, 2.4).toDouble();
}

double _relativeLuminance(Color color) {
  final double r = _channelLuminance((color.r * 255.0).roundToDouble());
  final double g = _channelLuminance((color.g * 255.0).roundToDouble());
  final double b = _channelLuminance((color.b * 255.0).roundToDouble());
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// WCAG contrast ratio between two opaque colors.
double _contrastRatio(Color a, Color b) {
  final double la = _relativeLuminance(a) + 0.05;
  final double lb = _relativeLuminance(b) + 0.05;
  return la > lb ? la / lb : lb / la;
}

Widget _wrap(Widget child, {required bool dark}) {
  return MaterialApp(
    theme: dark ? FmAppTheme.dark() : FmAppTheme.light(),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('FmToast (widget) — anatomy per kind', () {
    testWidgets('undo kind: solid green, checkmark, Undo action, bar',
        (tester) async {
      await tester.pumpWidget(_wrap(
        const FmToast(kind: FmToastKind.undo, text: '"Milk" removed'),
        dark: true,
      ));

      expect(find.text('"Milk" removed'), findsOneWidget);
      expect(find.text('UNDO'), findsOneWidget);
      expect(find.byKey(const Key('fm-toast-bar')), findsOneWidget);

      final Container card = tester.widget<Container>(
        find.byKey(const Key('fm-toast')),
      );
      final BoxDecoration decoration = card.decoration! as BoxDecoration;
      expect(decoration.color, FmColorScheme.dark().greenFill);
      expect(decoration.border, isNull);
    });

    testWidgets('info kind: dark card, checkmark, no action, no bar',
        (tester) async {
      await tester.pumpWidget(_wrap(
        const FmToast(kind: FmToastKind.info, text: 'Sorted into Dairy'),
        dark: true,
      ));

      expect(find.text('Sorted into Dairy'), findsOneWidget);
      expect(find.text('UNDO'), findsNothing);
      expect(find.text('AI'), findsNothing);
      expect(find.byKey(const Key('fm-toast-bar')), findsNothing);

      final Container card = tester.widget<Container>(
        find.byKey(const Key('fm-toast')),
      );
      final BoxDecoration decoration = card.decoration! as BoxDecoration;
      expect(decoration.color, FmColorScheme.dark().surfaceCard);
      expect(decoration.border, isNotNull);
    });

    testWidgets('added kind: dark card, sparkle, AI action, no bar',
        (tester) async {
      await tester.pumpWidget(_wrap(
        const FmToast(kind: FmToastKind.added, text: 'Sorted into Dairy'),
        dark: true,
      ));

      expect(find.text('Sorted into Dairy'), findsOneWidget);
      expect(find.text('AI'), findsOneWidget);
      expect(find.byKey(const Key('fm-toast-bar')), findsNothing);

      final Container card = tester.widget<Container>(
        find.byKey(const Key('fm-toast')),
      );
      final BoxDecoration decoration = card.decoration! as BoxDecoration;
      expect(decoration.color, FmColorScheme.dark().surfaceCard);
    });

    testWidgets('undo kind onTap fires when the body is tapped',
        (tester) async {
      int tapCount = 0;
      await tester.pumpWidget(_wrap(
        FmToast(
          kind: FmToastKind.undo,
          text: '"Milk" removed',
          onTap: () => tapCount++,
        ),
        dark: true,
      ));

      await tester.tap(find.byKey(const Key('fm-toast')));
      expect(tapCount, 1);
    });
  });

  group('FmToast — bug class (a): long message + action overflow', () {
    for (final double width in <double>[360, 390, 412]) {
      testWidgets(
          'undo kind at ${width}dp with a long message + Undo action does not overflow',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(MaterialApp(
          theme: FmAppTheme.dark(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: FmToast(
                kind: FmToastKind.undo,
                text:
                    '"Extra virgin cold-pressed organic olive oil, 1 litre bottle" removed',
                onTap: () {},
              ),
            ),
          ),
        ));
        await tester.pump();

        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'added kind at ${width}dp with a long message + AI action does not overflow',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(MaterialApp(
          theme: FmAppTheme.dark(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: FmToast(
                kind: FmToastKind.added,
                text:
                    'Sorted into Extra Virgin Cold Pressed Specialty Oils & Vinegars',
              ),
            ),
          ),
        ));
        await tester.pump();

        expect(tester.takeException(), isNull);
      });
    }
  });

  group('FmToast — bug class (c): text/icon contrast per kind, both themes',
      () {
    for (final bool dark in <bool>[true, false]) {
      final String themeName = dark ? 'dark' : 'light';
      final FmColorScheme colors =
          dark ? FmColorScheme.dark() : FmColorScheme.light();

      test('$themeName: undo text/icon color clears WCAG AA small-text '
          'contrast (4.5:1) on colors.green', () {
        // Bold 14px text is close to, but strictly under, WCAG's "large
        // text" cutoff (18.66px-bold), so the real bar is 4.5:1 (SC 1.4.3).
        // This used to use `colors.checkGlyph` (~3.97:1 in light mode,
        // under 4.5) — fixed to `colors.textOnAccent`, a token added
        // specifically for small text set directly on `colors.green`
        // (2026-08-15, see `FmColorScheme.textOnAccent`'s doc comment and
        // the matching `FmChip` fix). No more 3.0 floor: assert the real
        // bar now that it's actually met.
        final Color foreground = colors.textOnAccent;
        final double ratio = _contrastRatio(foreground, colors.greenFill);
        expect(ratio, greaterThanOrEqualTo(4.5),
            reason:
                'undo toast text/icon ($foreground) on colors.greenFill (${colors.greenFill}) '
                'must clear WCAG AA small-text contrast in $themeName mode; ratio was $ratio');
      });

      test('$themeName: info/added text color is legible on surfaceCard', () {
        final double ratio =
            _contrastRatio(colors.textPrimary, colors.surfaceCard);
        expect(ratio, greaterThanOrEqualTo(4.5),
            reason:
                'info/added toast text (${colors.textPrimary}) on surfaceCard '
                '(${colors.surfaceCard}) must stay WCAG-AA legible in $themeName '
                'mode; ratio was $ratio');
      });

      test('$themeName: info/added icon+action color is legible on surfaceCard',
          () {
        final double ratio = _contrastRatio(colors.green, colors.surfaceCard);
        expect(ratio, greaterThanOrEqualTo(3.0),
            reason:
                'info/added toast icon/AI-action (${colors.green}) on surfaceCard '
                '(${colors.surfaceCard}) must stay legible (large/iconic content, '
                'WCAG-AA graphical minimum) in $themeName mode; ratio was $ratio');
      });

      testWidgets('$themeName: undo toast renders with theme-correct colors',
          (tester) async {
        await tester.pumpWidget(_wrap(
          const FmToast(kind: FmToastKind.undo, text: '"Milk" removed'),
          dark: dark,
        ));

        final Container card = tester.widget<Container>(
          find.byKey(const Key('fm-toast')),
        );
        final BoxDecoration decoration = card.decoration! as BoxDecoration;
        expect(decoration.color, colors.greenFill);

        final Text textWidget = tester.widget<Text>(
          find.text('"Milk" removed'),
        );
        expect(textWidget.style!.color, colors.textOnAccent);
      });

      testWidgets('$themeName: info toast renders with theme-correct colors',
          (tester) async {
        await tester.pumpWidget(_wrap(
          const FmToast(kind: FmToastKind.info, text: 'Left "Roommates"'),
          dark: dark,
        ));

        final Text textWidget = tester.widget<Text>(
          find.text('Left "Roommates"'),
        );
        expect(textWidget.style!.color, colors.textPrimary);
      });
    }
  });

  group('FmToastController + FmToastHost', () {
    testWidgets('shows nothing when no toast has been shown', (tester) async {
      final FmToastController controller = FmToastController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_wrap(
        FmToastHost(controller: controller),
        dark: true,
      ));

      expect(find.byKey(const Key('fm-toast')), findsNothing);
    });

    testWidgets('show() renders the toast; a second show() replaces it',
        (tester) async {
      final FmToastController controller = FmToastController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_wrap(
        FmToastHost(controller: controller),
        dark: true,
      ));

      controller.show(const FmToastSpec.info('List duplicated'));
      await tester.pump();
      expect(find.text('List duplicated'), findsOneWidget);

      controller.show(const FmToastSpec.info('Joined "Roommates"'));
      await tester.pump();
      expect(find.text('List duplicated'), findsNothing);
      expect(find.text('Joined "Roommates"'), findsOneWidget);

      controller.dismiss();
      await tester.pump();
    });

    testWidgets(
        'undo toast auto-dismisses after 4000ms without invoking onUndo',
        (tester) async {
      final FmToastController controller = FmToastController();
      addTearDown(controller.dispose);
      bool undone = false;
      await tester.pumpWidget(_wrap(
        FmToastHost(controller: controller),
        dark: true,
      ));

      controller.show(FmToastSpec.undo(
        text: '"Milk" removed',
        onUndo: () => undone = true,
      ));
      await tester.pump();
      expect(find.text('"Milk" removed'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 3999));
      expect(find.text('"Milk" removed'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2));
      expect(find.text('"Milk" removed'), findsNothing);
      expect(undone, isFalse);
    });

    testWidgets('info/added toast auto-dismisses after 2600ms',
        (tester) async {
      final FmToastController controller = FmToastController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_wrap(
        FmToastHost(controller: controller),
        dark: true,
      ));

      controller.show(const FmToastSpec.added('Sorted into Dairy'));
      await tester.pump();
      expect(find.text('Sorted into Dairy'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2599));
      expect(find.text('Sorted into Dairy'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2));
      expect(find.text('Sorted into Dairy'), findsNothing);
    });

    testWidgets('tapping an undo toast invokes onUndo and dismisses early',
        (tester) async {
      final FmToastController controller = FmToastController();
      addTearDown(controller.dispose);
      bool undone = false;
      await tester.pumpWidget(_wrap(
        FmToastHost(controller: controller),
        dark: true,
      ));

      controller.show(FmToastSpec.undo(
        text: '"Milk" removed',
        onUndo: () => undone = true,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180)); // entrance slide

      await tester.tap(find.byKey(const Key('fm-toast')));
      await tester.pump();

      expect(undone, isTrue);
      expect(find.text('"Milk" removed'), findsNothing);
    });

    testWidgets('tapping an info toast does nothing (non-interactive)',
        (tester) async {
      final FmToastController controller = FmToastController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_wrap(
        FmToastHost(controller: controller),
        dark: true,
      ));

      controller.show(const FmToastSpec.info('List duplicated'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180)); // entrance slide

      await tester.tap(find.byKey(const Key('fm-toast')));
      await tester.pump();

      // Still showing — an info toast has no onTap wired (cursor:default in
      // the prototype), see ToastNotifications.md §3.
      expect(find.text('List duplicated'), findsOneWidget);

      controller.dismiss();
      await tester.pump();
    });

    testWidgets('undo toast countdown bar drains toward the dismiss time',
        (tester) async {
      final FmToastController controller = FmToastController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_wrap(
        FmToastHost(controller: controller),
        dark: true,
      ));

      controller.show(FmToastSpec.undo(text: 'x', onUndo: () {}));
      await tester.pump();

      double currentProgress() =>
          tester.widget<FmToast>(find.byType(FmToast)).progress!;

      final double progressAtStart = currentProgress();
      await tester.pump(const Duration(milliseconds: 2000));
      final double progressAtHalf = currentProgress();

      expect(progressAtStart, closeTo(1, 0.05));
      expect(progressAtHalf, lessThan(progressAtStart));
      expect(progressAtHalf, closeTo(0.5, 0.05));

      await tester.pump(const Duration(milliseconds: 2000));
    });
  });
}
