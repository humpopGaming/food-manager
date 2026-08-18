// Widgetbook catalog entrypoint (spec 008, FR-006). Run with:
//   flutter run -t lib/widgetbook_main.dart
// or `deploy/run-widgetbook.ps1` (boots the emulator first). This file, and
// everything under `lib/design/**/*.widgetbook.dart`, is the ONLY place the
// `widgetbook` package may be imported — the production entrypoint
// (lib/main.dart) never references it, so tree-shaking drops it from the
// release AAB (SC-004).
import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import 'design/theme.dart';
import 'design/core/chip.widgetbook.dart' as chip;
import 'design/feedback/toast.widgetbook.dart' as toast;
import 'design/list/item_row.widgetbook.dart' as item_row;
import 'design/lists/add_category_bar.widgetbook.dart' as add_category_bar;
import 'design/lists/add_item_bar.widgetbook.dart' as add_item_bar;
import 'design/lists/add_list_bar.widgetbook.dart' as add_list_bar;
import 'design/lists/all_done_notice.widgetbook.dart' as all_done_notice;
import 'design/lists/category_row.widgetbook.dart' as category_row;
import 'design/lists/checked_items_section.widgetbook.dart'
    as checked_items_section;
import 'design/lists/collaborators_sheet.widgetbook.dart'
    as collaborators_sheet;
import 'design/lists/edit_category_sheet.widgetbook.dart'
    as edit_category_sheet;
import 'design/lists/edit_item_sheet.widgetbook.dart' as edit_item_sheet;
import 'design/lists/join_shared_list_sheet.widgetbook.dart'
    as join_shared_list_sheet;
import 'design/lists/list_actions_sheet.widgetbook.dart' as list_actions_sheet;
import 'design/lists/list_row.widgetbook.dart' as list_row;
import 'design/lists/lists_home_empty_state.widgetbook.dart'
    as lists_home_empty_state;
import 'design/lists/share_list_sheet.widgetbook.dart' as share_list_sheet;
import 'design/lists/shopping_empty_state.widgetbook.dart'
    as shopping_empty_state;
import 'design/lists/shopping_progress_bar.widgetbook.dart'
    as shopping_progress_bar;
import 'design/nav/top_nav_bar.widgetbook.dart' as top_nav_bar;
import 'design/overlays/bottom_sheet_shell.widgetbook.dart'
    as bottom_sheet_shell;
import 'design/overlays/confirm_dialog.widgetbook.dart' as confirm_dialog;
import 'design/settings/settings_group.widgetbook.dart' as settings_group;
import 'design/settings/settings_option_picker_sheet.widgetbook.dart'
    as settings_option_picker_sheet;
import 'design/settings/settings_row.widgetbook.dart' as settings_row;
import 'design/settings/voice_assistance_sheet.widgetbook.dart'
    as voice_assistance_sheet;
import 'design/settings/voice_assistant_detail.widgetbook.dart'
    as voice_assistant_detail;

void main() {
  runApp(const FoodManagerWidgetbookApp());
}

class FoodManagerWidgetbookApp extends StatelessWidget {
  const FoodManagerWidgetbookApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Widgetbook.material(
      directories: [
        WidgetbookFolder(
          name: 'core',
          children: [chip.useCases],
        ),
        WidgetbookFolder(
          name: 'feedback',
          children: [toast.useCases],
        ),
        WidgetbookFolder(
          name: 'list',
          children: [item_row.useCases],
        ),
        WidgetbookFolder(
          name: 'lists',
          children: [
            add_category_bar.useCases,
            add_item_bar.useCases,
            add_list_bar.useCases,
            all_done_notice.useCases,
            category_row.useCases,
            checked_items_section.useCases,
            collaborators_sheet.useCases,
            edit_category_sheet.useCases,
            edit_item_sheet.useCases,
            join_shared_list_sheet.useCases,
            list_actions_sheet.useCases,
            list_row.useCases,
            lists_home_empty_state.useCases,
            share_list_sheet.useCases,
            shopping_empty_state.useCases,
            shopping_progress_bar.useCases,
          ],
        ),
        WidgetbookFolder(
          name: 'nav',
          children: [top_nav_bar.useCases],
        ),
        WidgetbookFolder(
          name: 'overlays',
          children: [bottom_sheet_shell.useCases, confirm_dialog.useCases],
        ),
        WidgetbookFolder(
          name: 'settings',
          children: [
            settings_group.useCases,
            settings_option_picker_sheet.useCases,
            settings_row.useCases,
            voice_assistance_sheet.useCases,
            voice_assistant_detail.useCases,
          ],
        ),
      ],
      addons: [
        ThemeAddon<ThemeData>(
          themes: [
            WidgetbookTheme(name: 'Dark', data: FmAppTheme.dark()),
            WidgetbookTheme(name: 'Light', data: FmAppTheme.light()),
          ],
          themeBuilder: (context, theme, child) => Theme(
            data: theme,
            child: child,
          ),
        ),
        DeviceFrameAddon(
          devices: [Devices.android.mediumPhone],
        ),
      ],
    );
  }
}
