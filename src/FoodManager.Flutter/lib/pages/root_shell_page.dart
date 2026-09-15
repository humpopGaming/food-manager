import 'dart:async';

import 'package:flutter/material.dart';

import '../models/shopping_list.dart';
import '../services/app_services.dart';
import '../theme.dart';
import 'fridge_page.dart';
import 'lists_home_page.dart';
import 'recipes_page.dart';
import 'settings_page.dart';
import 'shopping_list_page.dart';

/// App-level 4-tab shell (spec 014, T-SL-17): List / Fridge / Recipes /
/// Settings, matching Stitch's Shopping List mockup's persistent bottom bar.
/// The app previously had no persistent bottom navigation at all — just a
/// single `Navigator` stack rooted directly at [ListsHomePage] (see
/// `main.dart`'s prior doc comment, itself describing a removal of an
/// earlier 3-tab bar). This reintroduces a bottom bar as this shell's own
/// `IndexedStack`, one layer above that same single-`Navigator` stack.
///
/// Nav-model decision (2026-09-15, STITCH-HANDOVER.md §2.1/§2.6): Stitch's
/// real Shopping List screen has no back arrow and a bottom-nav tab
/// literally labeled "My Lists" — the user resolved the resulting
/// per-list-vs-unified-view question by keeping this app's real multi-list
/// architecture, but moving the "back to Lists Home" affordance from an
/// app-bar back arrow onto that same bottom-nav tab. So tab 0 ("My Lists")
/// is no longer just `ListsHomePage` pushing `ShoppingListPage` onto the app
/// `Navigator` (which would cover this shell, bar included, full-screen);
/// instead this shell itself tracks which list (if any) is open and swaps
/// tab 0's own content between the two pages, keeping the bottom nav bar
/// visible the whole time. Tapping "My Lists" while a list is already open
/// (or the Android back gesture) returns to Lists Home. Every OTHER tab's
/// root page still pushes its own sub-pages onto the app's one `Navigator`
/// as before (nothing about Fridge/Recipes/Settings changes here).
///
/// Fridge and Recipes (T-SL-17 follow-up) are placeholder tabs — see
/// [FridgePage]/[RecipesPage]'s own headers; Settings is the same
/// [SettingsPage] also reachable via each list's List Options sheet, now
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
  ShoppingList? _selectedList;
  final GlobalKey<ListsHomePageState> _listsHomeKey = GlobalKey<ListsHomePageState>();

  void _openList(ShoppingList list) {
    setState(() => _selectedList = list);
  }

  /// Tapping "My Lists" while a list is open, or the Android back gesture,
  /// both return to Lists Home the same way.
  void _returnToListsHome() {
    setState(() => _selectedList = null);
  }

  void _onListDeleted(ShoppingList deleted) {
    setState(() => _selectedList = null);
    final ListsHomePageState? listsHome = _listsHomeKey.currentState;
    listsHome?.showUndoForDeletedList(deleted);
    unawaited(listsHome?.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final Widget tab0 = _selectedList == null
        ? ListsHomePage(key: _listsHomeKey, services: widget.services, onOpenList: _openList)
        : ShoppingListPage(services: widget.services, list: _selectedList!, onDeleted: _onListDeleted);

    final List<Widget> tabs = <Widget>[
      tab0,
      const FridgePage(),
      const RecipesPage(),
      SettingsPage(services: widget.services),
    ];

    return PopScope(
      // Only intercept the system back gesture while a list is open on tab
      // 0 — every other state (Lists Home itself, any other tab) keeps
      // Android's normal back behavior (exiting the app at this root
      // screen), same as before this shell tracked list selection.
      canPop: !(_selectedIndex == 0 && _selectedList != null),
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) {
          _returnToListsHome();
        }
      },
      child: Scaffold(
        body: IndexedStack(index: _selectedIndex, children: tabs),
        bottomNavigationBar: NavigationBar(
          backgroundColor: AppColors.surfaceCard,
          // STITCH-HANDOVER.md §2.6: a pill behind the icon only, not a
          // filled pill behind icon+label together (Flutter's `NavigationBar`
          // already only ever indicates the icon slot — just retint it).
          indicatorColor: const Color(0x9992F7C3),
          selectedIndex: _selectedIndex,
          onDestinationSelected: (int index) {
            if (index == 0 && _selectedIndex == 0 && _selectedList != null) {
              _returnToListsHome();
              return;
            }
            setState(() => _selectedIndex = index);
          },
          destinations: const <NavigationDestination>[
            NavigationDestination(icon: Icon(Icons.list_alt), label: 'My Lists'),
            NavigationDestination(icon: Icon(Icons.kitchen_outlined), label: 'Pantry & Fridge'),
            NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'Recipes'),
            NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
          ],
        ),
      ),
    );
  }
}
