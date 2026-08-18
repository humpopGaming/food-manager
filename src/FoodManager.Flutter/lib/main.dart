import 'dart:async';

import 'package:flutter/material.dart';

import 'design/design.dart';
import 'pages/lists_home_page.dart';
import 'services/app_services.dart';
import 'services/list_migration.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // One-time, idempotent migration to the multi-list `lists.json` model
  // (research.md §6) — must run before anything reads it.
  await ListMigration().run();
  final AppServices services = AppServices();
  services.errorReportingService
    ..registerGlobalHandlers()
    ..startAutomaticFlushing();
  // Rehydrates Google sign-in state left over from a previous session (e.g.
  // the "Set as Alexa voice list" option on Lists Home depends on it) —
  // otherwise every cold start reads as signed-out until the user re-signs
  // in manually, even though Google itself still remembers them.
  await services.googleSignInService.restoreSession();
  runApp(FoodManagerApp(services: services));
}

/// Root widget: light + dark Material theme (follows the system setting) +
/// a single `Navigator` stack rooted at Lists Home (FR-014), replacing the
/// old fixed 3-tab bottom navigation.
class FoodManagerApp extends StatelessWidget {
  const FoodManagerApp({required this.services, super.key});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FoodManager',
      debugShowCheckedModeBanner: false,
      theme: FmAppTheme.light(),
      darkTheme: FmAppTheme.dark(),
      themeMode: ThemeMode.system,
      home: ListsHomePage(services: services),
    );
  }
}
