import 'dart:async';

import 'package:flutter/material.dart';

import 'pages/category_management_page.dart';
import 'pages/settings_page.dart';
import 'pages/shopping_list_page.dart';
import 'services/app_services.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final AppServices services = AppServices();
  services.errorReportingService
    ..registerGlobalHandlers()
    ..startAutomaticFlushing();
  unawaited(services.startHubIfShared());
  runApp(FoodManagerApp(services: services));
}

/// Root widget: dark Material theme + a bottom-tab shell mirroring
/// `AppShell.xaml`'s three tabs (Shopping List, Categories, Settings).
class FoodManagerApp extends StatelessWidget {
  const FoodManagerApp({required this.services, super.key});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FoodManager',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: _AppShell(services: services),
    );
  }
}

class _AppShell extends StatefulWidget {
  const _AppShell({required this.services});

  final AppServices services;

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final List<Widget> pages = <Widget>[
      ShoppingListPage(services: widget.services),
      CategoryManagementPage(services: widget.services),
      SettingsPage(services: widget.services),
    ];

    return Scaffold(
      body: IndexedStack(index: _tabIndex, children: pages),
      bottomNavigationBar: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.borderSubtle, width: 1)),
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: AppColors.appBackground,
            indicatorColor: Colors.transparent,
            labelTextStyle: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
              final bool selected = states.contains(WidgetState.selected);
              return TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: selected ? AppColors.primary : AppColors.textFaint,
              );
            }),
            iconTheme: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
              final bool selected = states.contains(WidgetState.selected);
              return IconThemeData(color: selected ? AppColors.primary : AppColors.textFaint);
            }),
          ),
          child: NavigationBar(
            selectedIndex: _tabIndex,
            onDestinationSelected: (int index) => setState(() => _tabIndex = index),
            backgroundColor: AppColors.appBackground,
            surfaceTintColor: Colors.transparent,
            destinations: const <Widget>[
              NavigationDestination(icon: Icon(Icons.checklist), label: 'Shopping List'),
              NavigationDestination(icon: Icon(Icons.category_outlined), label: 'Categories'),
              NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
            ],
          ),
        ),
      ),
    );
  }
}
