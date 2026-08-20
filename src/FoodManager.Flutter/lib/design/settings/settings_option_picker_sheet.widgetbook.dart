// Widgetbook use-cases for `FmSettingsOptionPickerSheet` (spec 008, FR-007).
// Only ever imported from `lib/widgetbook_main.dart` — the `widgetbook`
// package must never leak into the production entrypoint (SC-004).
//
// Covers, per `specs/008-design-system-component-library/extractions/
// PickerAndVoiceAssistance.md` §1a: the checked-items and list-item-size
// pickers (the two real callers), and a long-label overflow demo at 360dp.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmSettingsOptionPickerSheet',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Checked items (auto-delete timing)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open "Checked items" picker',
        builder: (BuildContext context) => FmSettingsOptionPickerSheet<String>(
          title: 'Checked items',
          description: 'Checked items are automatically deleted after this time.',
          selected: '10m',
          onSelect: (String v) => debugPrint('selected: $v'),
          options: const <FmPickerOption<String>>[
            FmPickerOption<String>(value: '5m', label: 'After 5 minutes'),
            FmPickerOption<String>(value: '10m', label: 'After 10 minutes'),
            FmPickerOption<String>(value: '20m', label: 'After 20 minutes'),
            FmPickerOption<String>(value: '30m', label: 'After 30 minutes'),
          ],
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'List item size (density)',
      builder: (BuildContext context) => _OpenSheetDemo(
        buttonLabel: 'Open "List item size" picker',
        builder: (BuildContext context) => FmSettingsOptionPickerSheet<String>(
          title: 'List item size',
          description: 'Controls the row size of shopping list and category items.',
          selected: 'medium',
          onSelect: (String v) => debugPrint('selected: $v'),
          options: const <FmPickerOption<String>>[
            FmPickerOption<String>(value: 'small', label: 'Small'),
            FmPickerOption<String>(value: 'medium', label: 'Medium'),
            FmPickerOption<String>(value: 'large', label: 'Large'),
          ],
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Long option label at 360dp (overflow regression)',
      builder: (BuildContext context) => SizedBox(
        width: 360,
        child: _OpenSheetDemo(
          buttonLabel: 'Open picker with a long option label',
          builder: (BuildContext context) => const FmSettingsOptionPickerSheet<String>(
            title: 'Checked items',
            description: 'Checked items are automatically deleted after this time.',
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
        ),
      ),
    ),
  ],
);

void _noop(String _) {}

/// A button that opens [builder] via `showFmBottomSheet`, so the sheet's
/// real drag-to-dismiss/backdrop-dismiss/Done behaviors are all exercisable
/// live in the viewer rather than shown as a static state (FR-005c).
class _OpenSheetDemo extends StatelessWidget {
  const _OpenSheetDemo({required this.buttonLabel, required this.builder});

  final String buttonLabel;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton(
        onPressed: () => showFmBottomSheet<void>(context, builder: builder),
        child: Text(buttonLabel, textAlign: TextAlign.center),
      ),
    );
  }
}
