import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child, {double width = 400}) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(
      backgroundColor: _colors.canvas,
      body: SizedBox(width: width, child: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  group('FmVoiceAssistantDetail', () {
    testWidgets('enabled state: green status, disable-affordance toggle',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          FmVoiceAssistantDetail(
            statusLabel: 'Enabled',
            statusEnabled: true,
            toggleLabel: 'Disable Amazon Alexa',
            toggleIsEnableAction: false,
            onToggle: () {},
          ),
        ),
      );

      expect(find.text('Status'), findsOneWidget);
      final Text status =
          tester.widget<Text>(find.byKey(const Key('fm-voice-assistant-detail-status')));
      expect(status.data, 'ENABLED');
      expect(status.style!.color, _colors.green);
      expect(find.text('Disable Amazon Alexa'), findsOneWidget);

      final Material toggle = tester.widget<Material>(
        find.byKey(const Key('fm-voice-assistant-detail-toggle')),
      );
      expect(toggle.color, Colors.transparent);
      final Text label = tester.widget<Text>(find.text('Disable Amazon Alexa'));
      expect(label.style!.color, _colors.red);
    });

    testWidgets('disabled state: muted status, enable-affordance toggle',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          FmVoiceAssistantDetail(
            statusLabel: 'Disabled',
            statusEnabled: false,
            toggleLabel: 'Enable Amazon Alexa',
            toggleIsEnableAction: true,
            onToggle: () {},
          ),
        ),
      );

      final Text status =
          tester.widget<Text>(find.byKey(const Key('fm-voice-assistant-detail-status')));
      expect(status.data, 'DISABLED');
      expect(status.style!.color, _colors.textMuted);

      final Material toggle = tester.widget<Material>(
        find.byKey(const Key('fm-voice-assistant-detail-toggle')),
      );
      expect(toggle.color, _colors.yellow);
      final Text label = tester.widget<Text>(find.text('Enable Amazon Alexa'));
      expect(label.style!.color, _colors.textOnAccent);
    });

    testWidgets(
        'toggle label clears WCAG AA small-text contrast (4.5:1) against '
        'yellow in BOTH themes', (tester) async {
      // Regression test (2026-08-15 critic finding): the label previously
      // used `checkGlyph`, correctly tuned for icon-scale content (3:1)
      // but measured ~3.25:1 as small text against light-theme yellow —
      // under WCAG AA's 4.5:1 bar. Fixed to `textOnAccent`.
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

    testWidgets('renders all 4 default instruction steps, numbered', (tester) async {
      await tester.pumpWidget(
        _wrap(
          FmVoiceAssistantDetail(
            statusLabel: 'Disabled',
            statusEnabled: false,
            toggleLabel: 'Enable Amazon Alexa',
            toggleIsEnableAction: true,
            onToggle: () {},
          ),
        ),
      );

      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      for (final String instruction in kDefaultAlexaInstructions) {
        expect(find.text(instruction), findsOneWidget);
      }
    });

    testWidgets('tapping the toggle button invokes onToggle', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        _wrap(
          FmVoiceAssistantDetail(
            statusLabel: 'Disabled',
            statusEnabled: false,
            toggleLabel: 'Enable Amazon Alexa',
            toggleIsEnableAction: true,
            onToggle: () => tapped = true,
          ),
        ),
      );

      await tester.ensureVisible(find.byKey(const Key('fm-voice-assistant-detail-toggle')));
      await tester.tap(find.byKey(const Key('fm-voice-assistant-detail-toggle')));
      expect(tapped, isTrue);
    });

    testWidgets('busy: toggle shows a spinner and does not respond to taps',
        (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        _wrap(
          FmVoiceAssistantDetail(
            statusLabel: 'Disabled',
            statusEnabled: false,
            toggleLabel: 'Enable Amazon Alexa',
            toggleIsEnableAction: true,
            busy: true,
            onToggle: () => tapped = true,
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Enable Amazon Alexa'), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('fm-voice-assistant-detail-toggle')));
      await tester.tap(find.byKey(const Key('fm-voice-assistant-detail-toggle')));
      expect(tapped, isFalse);
    });

    // Regression: a long custom instruction / status label on a narrow
    // phone must not overflow (missing Expanded/Flexible bug class).
    testWidgets('long status label on a 360dp-wide screen does not overflow',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          FmVoiceAssistantDetail(
            statusLabel: 'Enabled and fully linked to a very long household list name',
            statusEnabled: true,
            toggleLabel: 'Disable Amazon Alexa',
            toggleIsEnableAction: false,
            onToggle: () {},
          ),
          width: 360,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('long custom instruction wraps without overflowing at 360dp',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          FmVoiceAssistantDetail(
            statusLabel: 'Disabled',
            statusEnabled: false,
            toggleLabel: 'Enable Amazon Alexa',
            toggleIsEnableAction: true,
            onToggle: () {},
            instructions: const <String>[
              'This is a deliberately very long single instruction step, written to check '
                  'that wrapping body text inside the numbered instructions card never '
                  'overflows the row horizontally on a narrow 360dp-wide Android phone screen.',
            ],
          ),
          width: 360,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('long toggle label on a 360dp-wide screen does not overflow',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          FmVoiceAssistantDetail(
            statusLabel: 'Disabled',
            statusEnabled: false,
            toggleLabel:
                'Enable Amazon Alexa Voice Control For This Household Right Now',
            toggleIsEnableAction: true,
            onToggle: () {},
          ),
          width: 360,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
