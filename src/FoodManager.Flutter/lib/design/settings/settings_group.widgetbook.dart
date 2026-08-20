// Widgetbook use-cases for `FmSettingsGroup` (spec 008, FR-007). Only ever
// imported from `lib/widgetbook_main.dart` — the `widgetbook` package must
// never leak into the production entrypoint (SC-004).
//
// Covers, per `specs/008-design-system-component-library/extractions/
// SettingsScreen.md`: a single-row group (no divider), a multi-row group
// with dividers, a group with a description, and a live interactive
// multi-group demo mirroring the real Settings screen's own composition
// (About / Shared lists / Checked items / List item size), with a real,
// exercisable selection change in the "Checked items" group (FR-005c).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmSettingsGroup',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Single row (no divider)',
      builder: (BuildContext context) => const Padding(
        padding: EdgeInsets.all(16),
        child: FmSettingsGroup(
          eyebrow: 'About',
          rows: <FmSettingsRow>[
            FmSettingsRow(label: 'Version', value: '2.4.1'),
          ],
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Multi-row with description and dividers',
      builder: (BuildContext context) => const Padding(
        padding: EdgeInsets.all(16),
        child: FmSettingsGroup(
          eyebrow: 'List item size',
          description: 'Controls the row size of shopping list and category items.',
          rows: <FmSettingsRow>[
            FmSettingsRow(label: 'Small'),
            FmSettingsRow(label: 'Medium', selected: true),
            FmSettingsRow(label: 'Large'),
          ],
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Live interactive Settings screen demo',
      builder: (BuildContext context) => const _SettingsScreenDemo(),
    ),
  ],
);

/// A real, exercisable stand-in for the Settings screen's own composition —
/// tapping a "Checked items" option actually changes the checkmark, same as
/// the real `SettingsService`-backed page (FR-005c: interactive, not a
/// static state list).
class _SettingsScreenDemo extends StatefulWidget {
  const _SettingsScreenDemo();

  @override
  State<_SettingsScreenDemo> createState() => _SettingsScreenDemoState();
}

class _SettingsScreenDemoState extends State<_SettingsScreenDemo> {
  int _deleteMinutes = 10;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const FmSettingsGroup(
            eyebrow: 'About',
            rows: <FmSettingsRow>[
              FmSettingsRow(label: 'Version', value: '2.4.1'),
            ],
          ),
          const SizedBox(height: 28),
          FmSettingsGroup(
            eyebrow: 'Shared lists',
            description:
                'Join a list someone else has shared with you using a one-time code.',
            rows: <FmSettingsRow>[
              FmSettingsRow(
                label: 'Accept shared list',
                chevron: true,
                onTap: () => debugPrint('open join-via-code sheet'),
              ),
            ],
          ),
          const SizedBox(height: 28),
          FmSettingsGroup(
            eyebrow: 'Checked items',
            description: 'Checked items are automatically deleted after this time.',
            rows: <int>[5, 10, 20, 30]
                .map(
                  (int minutes) => FmSettingsRow(
                    label: 'After $minutes minutes',
                    selected: minutes == _deleteMinutes,
                    onTap: () => setState(() => _deleteMinutes = minutes),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}
