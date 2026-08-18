// Widgetbook use-cases for `FmTopNavBar` (spec 008, FR-007). Only ever
// imported from `lib/widgetbook_main.dart` — the `widgetbook` package must
// never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec
// (`specs/008-design-system-component-library/extractions/TopNavBar.md`):
// with/without back button, with/without collaborators+share icons, empty
// vs. populated overflow menu (both the "hidden entirely" case and an
// interactive open menu with a danger option), and a long title that
// ellipsis-truncates. Demo data mirrors real screens from the prototype's
// own screen table (§5 of the extraction): "Shopping lists" (Lists Home,
// no back/icons/menu), "Whole foods" (an owned, shared list's items view:
// back + both icons + the owner's 4-option menu), "Reorder categories"
// (back + Settings-only menu, no icons), "Settings" (back only, no menu/
// icons — matches the app's real `SettingsPage`, which has none of these).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmTopNavBar',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Lists Home (no back, no icons, no menu)',
      builder: (BuildContext context) => const FmTopNavBar(title: 'Shopping lists'),
    ),
    WidgetbookUseCase(
      name: 'Settings (back only)',
      builder: (BuildContext context) => FmTopNavBar(
        title: 'Settings',
        showBackButton: true,
        onBack: () => debugPrint('back'),
      ),
    ),
    WidgetbookUseCase(
      name: 'Reorder categories (back + Settings-only menu)',
      builder: (BuildContext context) => FmTopNavBar(
        title: 'Reorder categories',
        showBackButton: true,
        onBack: () => debugPrint('back'),
        menuOptions: <FmTopNavBarMenuOption>[
          FmTopNavBarMenuOption(label: 'Settings', onSelect: () => debugPrint('Settings')),
        ],
      ),
    ),
    WidgetbookUseCase(
      name: 'Owned shared list "Whole foods" (back + both icons + full menu)',
      builder: (BuildContext context) => FmTopNavBar(
        title: 'Whole foods',
        showBackButton: true,
        onBack: () => debugPrint('back'),
        showCollaboratorsIcon: true,
        onCollaboratorsTap: () => debugPrint('open collaborators'),
        showShareIcon: true,
        onShareTap: () => debugPrint('open share'),
        menuOptions: <FmTopNavBarMenuOption>[
          FmTopNavBarMenuOption(
            label: 'Manage categories',
            onSelect: () => debugPrint('Manage categories'),
          ),
          FmTopNavBarMenuOption(
            label: 'Voice assistance',
            onSelect: () => debugPrint('Voice assistance'),
          ),
          FmTopNavBarMenuOption(
            label: 'Delete list',
            danger: true,
            onSelect: () => debugPrint('Delete list'),
          ),
          FmTopNavBarMenuOption(label: 'Settings', onSelect: () => debugPrint('Settings')),
        ],
      ),
    ),
    WidgetbookUseCase(
      name: 'List shared to this device (back + "Leave list" danger menu)',
      builder: (BuildContext context) => FmTopNavBar(
        title: "Roommate's groceries",
        showBackButton: true,
        onBack: () => debugPrint('back'),
        menuOptions: <FmTopNavBarMenuOption>[
          FmTopNavBarMenuOption(
            label: 'Leave list',
            danger: true,
            onSelect: () => debugPrint('Leave list'),
          ),
          FmTopNavBarMenuOption(label: 'Settings', onSelect: () => debugPrint('Settings')),
        ],
      ),
    ),
    WidgetbookUseCase(
      name: 'Long title truncates with an ellipsis',
      builder: (BuildContext context) => FmTopNavBar(
        title: 'A shopping list with a genuinely enormous name that would '
            'never fit on one line of a phone screen',
        showBackButton: true,
        onBack: () => debugPrint('back'),
      ),
    ),
  ],
);
