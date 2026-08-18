import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Future<void> _openSheet(
  WidgetTester tester,
  WidgetBuilder builder, {
  double width = 400,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: FmAppTheme.dark(),
      home: Scaffold(
        body: SizedBox(
          width: width,
          child: Builder(
            builder: (BuildContext context) => ElevatedButton(
              onPressed: () => showFmBottomSheet<void>(context, builder: builder),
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
  group('FmVoiceAssistanceSheet', () {
    testWidgets('renders title, description, Alexa row label and status',
        (tester) async {
      await _openSheet(
        tester,
        (_) => FmVoiceAssistanceSheet(
          alexaStatusLabel: 'Enabled',
          onOpenAlexaDetail: () {},
        ),
      );

      expect(find.text('Voice assistance'), findsOneWidget);
      expect(find.text('Available voice assistants.'), findsOneWidget);
      expect(find.text('Amazon Alexa'), findsOneWidget);
      final Text status =
          tester.widget<Text>(find.byKey(const Key('fm-voice-assistance-alexa-status')));
      expect(status.data, 'Enabled');
      expect(status.style!.color, _colors.textMuted);
      expect(find.byKey(const Key('fm-voice-assistance-chevron')), findsOneWidget);
    });

    testWidgets('tapping the Alexa row closes the sheet and calls onOpenAlexaDetail',
        (tester) async {
      bool opened = false;
      await _openSheet(
        tester,
        (_) => FmVoiceAssistanceSheet(
          alexaStatusLabel: 'Disabled',
          onOpenAlexaDetail: () => opened = true,
        ),
      );

      await tester.tap(find.byKey(const Key('fm-voice-assistance-alexa-row')));
      await tester.pumpAndSettle();

      expect(opened, isTrue);
      expect(find.text('Voice assistance'), findsNothing);
    });

    testWidgets('Done link closes the sheet', (tester) async {
      await _openSheet(
        tester,
        (_) => FmVoiceAssistanceSheet(
          alexaStatusLabel: 'Disabled',
          onOpenAlexaDetail: () {},
        ),
      );

      await tester.tap(find.byKey(const Key('fm-voice-assistance-done')));
      await tester.pumpAndSettle();

      expect(find.text('Voice assistance'), findsNothing);
    });

    // Regression: a long status string on a narrow phone must not overflow
    // the Alexa row (missing Expanded/Flexible bug class).
    testWidgets('long status label on a 360dp-wide screen does not overflow',
        (tester) async {
      await _openSheet(
        tester,
        (_) => FmVoiceAssistanceSheet(
          alexaStatusLabel:
              'Enabled and linked to a household with a very long designated list name',
          onOpenAlexaDetail: () {},
        ),
        width: 360,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
