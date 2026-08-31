import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'pages/analytics_disclosure.dart';
import 'pages/lists_home_page.dart';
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

/// Root widget: dark Material theme + a single `Navigator` stack rooted at
/// Lists Home (FR-014), replacing the old fixed 3-tab bottom navigation.
class FoodManagerApp extends StatefulWidget {
  const FoodManagerApp({required this.services, this.analyticsObserver, super.key});

  final AppServices services;
  final FirebaseAnalyticsObserver? analyticsObserver;

  @override
  State<FoodManagerApp> createState() => _FoodManagerAppState();
}

class _FoodManagerAppState extends State<FoodManagerApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // App-to-App redirect path (contracts/app-to-app-linking.md): Android
    // intercepts the verified App Link `https://{api-domain}/alexa/linked` and
    // hands it here as an incoming URI. Drives the fast redirect confirmation
    // (`alexa_a2a_returned`, `LinkConfirmedVia.redirect`); the resume-poll is
    // the slower SC-003 backstop.
    _linkSub = widget.services.deepLinkService.uriLinkStream.listen(_dispatchIncomingLink);
    unawaited(_consumeInitialLink());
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

  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<Uri>? _linkSub;

  Future<void> _consumeInitialLink() async {
    final Uri? uri = await widget.services.deepLinkService.getInitialLink();
    if (uri != null) _dispatchIncomingLink(uri);
  }

  void _dispatchIncomingLink(Uri uri) {
    if (uri.path == '/alexa/linked' || uri.path.endsWith('/alexa/linked')) {
      unawaited(widget.services.alexaConnectionService.handleIncomingLink(uri));
    }
  }

  @override
  void dispose() {
    unawaited(_linkSub?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The resume-poll is the SC-003 guarantee — a killed Alexa app or a dropped
      // deep link still resolves within 30s of the app next becoming active.
      unawaited(widget.services.alexaConnectionService.onAppResumed());
      unawaited(widget.services.alexaConnectionService.refresh());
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
      home: ListsHomePage(services: services),
    );
  }
}
