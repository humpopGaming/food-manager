// Widgetbook use-cases for `FmSettingsRow` (spec 008, FR-007). Only ever
// imported from `lib/widgetbook_main.dart` — the `widgetbook` package must
// never leak into the production entrypoint (SC-004).
//
// Covers, per `specs/008-design-system-component-library/extractions/
// SettingsScreen.md`: the read-only mono value row (Version), chevron-only
// navigational row (Accept shared list), trailing-text + chevron row
// (Delete after), trailing-text-only info row (Signed in as), selected vs.
// unselected picker-option rows, danger, and a long-value overflow demo at
// a 360dp width (the regression this piece specifically checked for).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmSettingsRow',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Read-only mono value (Version)',
      builder: (BuildContext context) =>
          const FmSettingsRow(label: 'Version', value: '2.4.1'),
    ),
    WidgetbookUseCase(
      name: 'Chevron-only navigational row (Accept shared list)',
      builder: (BuildContext context) => FmSettingsRow(
        label: 'Accept shared list',
        chevron: true,
        onTap: () => debugPrint('open join-via-code sheet'),
      ),
    ),
    WidgetbookUseCase(
      name: 'Trailing text + chevron (Delete after)',
      builder: (BuildContext context) => FmSettingsRow(
        label: 'Delete after',
        trailingText: '10 minutes',
        chevron: true,
        onTap: () => debugPrint('open checked-items-delay picker'),
      ),
    ),
    WidgetbookUseCase(
      name: 'Trailing text only, no chevron (Signed in as)',
      builder: (BuildContext context) => const FmSettingsRow(
        label: 'Signed in as',
        trailingText: 'shopper@example.com',
      ),
    ),
    WidgetbookUseCase(
      name: 'Selected picker option — green checkmark',
      builder: (BuildContext context) => const FmSettingsRow(
        label: '10 minutes',
        selected: true,
      ),
    ),
    WidgetbookUseCase(
      name: 'Unselected picker option',
      builder: (BuildContext context) => const FmSettingsRow(label: '20 minutes'),
    ),
    WidgetbookUseCase(
      name: 'Danger (destructive action)',
      builder: (BuildContext context) => FmSettingsRow(
        label: 'Delete list',
        danger: true,
        onTap: () => debugPrint('confirm delete'),
      ),
    ),
    WidgetbookUseCase(
      name: 'Plain action row, no trailing content (Sign out)',
      builder: (BuildContext context) => FmSettingsRow(
        label: 'Sign out',
        onTap: () => debugPrint('sign out'),
      ),
    ),
    WidgetbookUseCase(
      name: 'Long value on a 360dp-wide screen (overflow regression)',
      builder: (BuildContext context) => SizedBox(
        width: 360,
        child: const FmSettingsRow(
          label: 'Version',
          value: '2.4.1-debug+2026081501.a1b2c3d4e5f6.longbuildmeta',
        ),
      ),
    ),
  ],
);
