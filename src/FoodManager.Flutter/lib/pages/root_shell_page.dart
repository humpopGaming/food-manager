import 'package:flutter/material.dart';

import '../services/app_services.dart';
import '../theme.dart';
import 'fridge_page.dart';
import 'lists_home_page.dart';
import 'recipes_page.dart';
import 'settings_page.dart';

/// App-level 4-tab shell (spec 014, T-SL-17): List / Fridge / Recipes /
/// Settings, matching Stitch's Shopping List mockup's persistent bottom bar.
/// The app previously had no persistent bottom navigation at all — just a
/// single `Navigator` stack rooted directly at [ListsHomePage] (see
/// `main.dart`'s prior doc comment, itself describing a removal of an
/// earlier 3-tab bar). This reintroduces a bottom bar as this shell's own
/// `IndexedStack`, one layer above that same single-`Navigator` stack: each
/// tab's root page still pushes its own sub-pages (e.g. `ListsHomePage` →
/// `ShoppingListPage`) onto the app's one `Navigator`, which simply covers
/// this shell (bar included) full-screen while a sub-page is open, then
/// reveals it again — with whichever tab was selected still selected — on
/// pop. No nested per-tab `Navigator`s: nothing today needs a tab to keep
/// its own back-stack alive while another tab is shown.
///
/// Fridge and Recipes (T-SL-17 follow-up) are placeholder tabs — see
/// [FridgePage]/[RecipesPage]'s own headers; Settings is the same
/// [SettingsPage] already reachable via each list's List Options sheet, now
/// also a top-level destination (both entry points push/show the same
/// widget, no conflict).
class RootShellPage extends StatefulWidget {
  const RootShellPage({required this.services, super.key});

  final AppServices services;

  @override
  State<RootShellPage> createState() => _RootShellPageState();
}

class _RootShellPageState extends State<RootShellPage> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final List<Widget> tabs = <Widget>[
      ListsHomePage(services: widget.services),
      const FridgePage(),
      const RecipesPage(),
      SettingsPage(services: widget.services),
    ];

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: tabs),
      bottomNavigationBar: NavigationBar(
        backgroundColor: AppColors.surfaceCard,
        selectedIndex: _selectedIndex,
        onDestinationSelected: (int index) => setState(() => _selectedIndex = index),
        destinations: const <NavigationDestination>[
          NavigationDestination(icon: Icon(Icons.list_alt), label: 'List'),
          NavigationDestination(icon: Icon(Icons.kitchen_outlined), label: 'Fridge'),
          NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'Recipes'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
        ],
      ),
    );
  }
}
