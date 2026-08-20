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
  group('FmSettingsOptionPickerSheet', () {
    testWidgets('renders title, description, and every option label',
        (tester) async {
      await _openSheet(
        tester,
        (_) => const FmSettingsOptionPickerSheet<String>(
          title: 'Checked items',
          description: 'Checked items are automatically deleted after this time.',
          selected: '10m',
          onSelect: _noop,
          options: <FmPickerOption<String>>[
            FmPickerOption<String>(value: '5m', label: 'After 5 minutes'),
            FmPickerOption<String>(value: '10m', label: 'After 10 minutes'),
            FmPickerOption<String>(value: '20m', label: 'After 20 minutes'),
            FmPickerOption<String>(value: '30m', label: 'After 30 minutes'),
          ],
        ),
      );

      expect(find.text('Checked items'), findsOneWidget);
      expect(
        find.text('Checked items are automatically deleted after this time.'),
        findsOneWidget,
      );
      expect(find.text('After 5 minutes'), findsOneWidget);
      expect(find.text('After 10 minutes'), findsOneWidget);
      expect(find.text('After 20 minutes'), findsOneWidget);
      expect(find.text('After 30 minutes'), findsOneWidget);
    });

    testWidgets('shows exactly one green checkmark, on the selected option',
        (tester) async {
      await _openSheet(
        tester,
        (_) => const FmSettingsOptionPickerSheet<String>(
          title: 'List item size',
          description: 'Controls the row size.',
          selected: 'medium',
          onSelect: _noop,
          options: <FmPickerOption<String>>[
            FmPickerOption<String>(value: 'small', label: 'Small'),
            FmPickerOption<String>(value: 'medium', label: 'Medium'),
            FmPickerOption<String>(value: 'large', label: 'Large'),
          ],
        ),
      );

      expect(
        find.byKey(const Key('fm-settings-option-picker-checkmark')),
        findsOneWidget,
      );
      final Text medium = tester.widget<Text>(find.text('Medium'));
      expect(medium.style!.fontWeight, FontWeight.w600);
      expect(medium.style!.color, _colors.textPrimary);
      final Text small = tester.widget<Text>(find.text('Small'));
      expect(small.style!.fontWeight, FontWeight.w500);
      expect(small.style!.color, _colors.textSecondary);
    });

    testWidgets('tapping an option invokes onSelect with its value and closes the sheet',
        (tester) async {
      String? selected;
      await _openSheet(
        tester,
        (_) => FmSettingsOptionPickerSheet<String>(
          title: 'List item size',
          description: 'Controls the row size.',
          selected: 'medium',
          onSelect: (String value) => selected = value,
          options: const <FmPickerOption<String>>[
            FmPickerOption<String>(value: 'small', label: 'Small'),
            FmPickerOption<String>(value: 'medium', label: 'Medium'),
            FmPickerOption<String>(value: 'large', label: 'Large'),
          ],
        ),
      );

      await tester.tap(find.text('Large'));
      await tester.pumpAndSettle();

      expect(selected, 'large');
      expect(find.text('Large'), findsNothing);
    });

    testWidgets('Done link closes the sheet without selecting anything',
        (tester) async {
      String? selected;
      await _openSheet(
        tester,
        (_) => FmSettingsOptionPickerSheet<String>(
          title: 'Checked items',
          description: 'desc',
          selected: 'a',
          onSelect: (String value) => selected = value,
          options: const <FmPickerOption<String>>[
            FmPickerOption<String>(value: 'a', label: 'Option A'),
          ],
        ),
      );

      await tester.tap(find.byKey(const Key('fm-settings-option-picker-done')));
      await tester.pumpAndSettle();

      expect(selected, isNull);
      expect(find.text('Option A'), findsNothing);
    });

    // Regression: long option labels / long titles on narrow phones must
    // not overflow (this build-out's recurring "missing Expanded/Flexible
    // on a Row's dynamic-length text" bug class).
    testWidgets('long option label on a 360dp-wide screen does not overflow',
        (tester) async {
      await _openSheet(
        tester,
        (_) => const FmSettingsOptionPickerSheet<String>(
          title: 'Checked items',
          description: 'desc',
          selected: 'a',
          onSelect: _noop,
          options: <FmPickerOption<String>>[
            FmPickerOption<String>(
              value: 'a',
              label:
                  'After an extraordinarily long and specific amount of time has fully elapsed',
            ),
          ],
        ),
        width: 360,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('long title on a 412dp-wide screen does not overflow',
        (tester) async {
      await _openSheet(
        tester,
        (_) => const FmSettingsOptionPickerSheet<String>(
          title:
              'An extremely long picker sheet title that would never normally fit on one line',
          description: 'desc',
          selected: 'a',
          onSelect: _noop,
          options: <FmPickerOption<String>>[
            FmPickerOption<String>(value: 'a', label: 'Option A'),
          ],
        ),
        width: 412,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}

void _noop(String _) {}
