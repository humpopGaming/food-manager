import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'pages/analytics_disclosure.dart';
import 'pages/root_shell_page.dart';
import 'services/app_services.dart';
import 'services/list_migration.dart';
import 'theme.dart';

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

  // Assume the last-known Alexa link status immediately on cold start, so the Lists Home drawer
  // renders the right state without waiting on the background refresh below (spec 012 follow-up).
  await services.alexaConnectionService.hydrate();

  // Firebase Analytics (spec 012, FR-036). Guarded: without
  // android/app/google-services.json (T003, maintainer-manual) initializeApp
  // throws — the app must still run, analytics simply stays inert.
  final FirebaseAnalyticsObserver? analyticsObserver = await _initFirebase(services);

  runApp(FoodManagerApp(services: services, analyticsObserver: analyticsObserver));
}

Future<FirebaseAnalyticsObserver?> _initFirebase(AppServices services) async {
  try {
    await Firebase.initializeApp();
    await services.analyticsService.initialise();
    return FirebaseAnalyticsObserver(analytics: FirebaseAnalytics.instance);
  } catch (error, stackTrace) {
    if (kDebugMode) {
      debugPrint('Firebase Analytics unavailable (google-services.json missing?): $error');
    }
    unawaited(services.errorReportingService.captureError(error, stackTrace, screen: 'firebase_init'));
    return null;
  }
}

/// Root widget: dark Material theme + a single `Navigator` stack, rooted at
/// [RootShellPage] (spec 014, T-SL-17) — a 4-tab bottom-nav shell (List /
/// Fridge / Recipes / Settings) wrapping the same Lists-Home-first flow
/// (FR-014) this app has always used. See [RootShellPage]'s own header for
/// how that shell coexists with this single `Navigator`.
class FoodManagerApp extends StatefulWidget {
  const FoodManagerApp({required this.services, this.analyticsObserver, super.key});

  final AppServices services;
  final FirebaseAnalyticsObserver? analyticsObserver;

  @override
  State<FoodManagerApp> createState() => _FoodManagerAppState();
}

class _FoodManagerAppState extends State<FoodManagerApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // First read of the single source of truth (research.md §7).
    unawaited(widget.services.alexaConnectionService.refresh());
    // First-run analytics disclosure (FR-038) — shown once, non-blocking.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? ctx = _navigatorKey.currentContext;
      if (ctx != null) {
        unawaited(maybeShowAnalyticsDisclosure(ctx, widget.services.settingsService));
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Debounced so a plain foregrounding doesn't hit the network every single time. This is also
      // how a connect that finished in the Alexa app gets picked up if the user reopens Food
      // Manager without tapping "I've enabled it".
      unawaited(widget.services.alexaConnectionService.maybeRefresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppServices services = widget.services;
    final FirebaseAnalyticsObserver? analyticsObserver = widget.analyticsObserver;
    return MaterialApp(
      title: 'FoodManager',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      navigatorKey: _navigatorKey,
      navigatorObservers: <NavigatorObserver>[
        if (analyticsObserver != null) analyticsObserver,
      ],
      home: RootShellPage(services: services),
    );
  }
}
