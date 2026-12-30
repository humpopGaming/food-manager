import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'design/density_scope.dart';
import 'design/theme.dart';
import 'pages/app_update_prompt.dart';
import 'pages/first_launch_intro.dart';
import 'pages/guided_tour_layer.dart';
import 'pages/root_shell_page.dart';
import 'pages/voice_list_gap_dialog.dart';
import 'services/app_services.dart';
import 'services/firebase_bootstrap.dart';
import 'services/list_migration.dart';
import 'services/settings_service.dart' show kDarkModeEnabled;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final AppServices services = AppServices();
  // Registered before any other startup work so a failure there is captured, not lost.
  services.errorReportingService
    ..registerGlobalHandlers()
    ..startAutomaticFlushing();
  // One-time, idempotent migration to the multi-list `lists.json` model
  // (research.md §6) — must run before anything reads it. A failure is recorded (persisted to the
  // outbox before the rethrow) and then still surfaces, as it did before.
  try {
    await ListMigration().run();
  } catch (error, stackTrace) {
    await services.errorReportingService.captureError(error, stackTrace, screen: 'startup_migration');
    rethrow;
  }
  // Everything the first frame needs is independent of the others, so it is read concurrently
  // rather than one after another (cold start was ~3 s with these awaited in sequence).
  final List<Object?> started = await Future.wait<Object?>(<Future<Object?>>[
    // Hydrate the dark-mode preference before the first frame so
    // `MaterialApp.themeMode` never flashes the wrong theme on cold start.
    services.settingsService.getThemeMode(),
    // The chosen item size, which every page follows.
    services.settingsService.getListItemSize(),
    // Cached entitlement, so a paying user never sees an ad flash before the first frame.
    services.entitlementService.hydrate(),
    // Rehydrates Google sign-in state left over from a previous session (e.g.
    // the "Set as Alexa voice list" option on Lists Home depends on it) —
    // otherwise every cold start reads as signed-out until the user re-signs
    // in manually, even though Google itself still remembers them.
    services.googleSignInService.restoreSession(),
    // Assume the last-known Alexa link status immediately on cold start, so the Lists Home drawer
    // renders the right state without waiting on the background refresh below (spec 012 follow-up).
    services.alexaConnectionService.hydrate(),
    // The signed-in account (any sign-in method), from the local cache, before the first frame.
    services.authService.hydrate(),
    // Which features the user has already tried, so tips only offer new ones.
    services.featureTips.hydrate(),
    // Firebase Analytics (spec 012, FR-036). Guarded: without
    // android/app/google-services.json (T003, maintainer-manual) initializeApp
    // throws — the app must still run, analytics simply stays inert.
    _initFirebase(services),
  ]);
  final FirebaseAnalyticsObserver? analyticsObserver = started.last as FirebaseAnalyticsObserver?;
  // Asked of Google Play without holding up the first frame: a renewed subscription extends the
  // cached entitlement, a cancelled one ends it. Offline it quietly keeps what the user has.
  unawaited(services.entitlementService.syncWithStore());
  // The paywall's price and trial come from Play too, so it can never disagree with the store.
  unawaited(services.entitlementService.refreshOffer());

  // Spec 018 onboarding milestones — first-occurrence only, never refires on a later
  // launch. After Firebase init so the consent gate is already hydrated.
  unawaited(services.onboardingMilestoneTracker.recordFirstLaunch());
  // Also after Firebase init, for the same consent gate.
  unawaited(services.startTelemetry());

  runApp(FoodManagerApp(services: services, analyticsObserver: analyticsObserver));
  // Invite links (open-testing feedback): the link that opened the app, links while it runs, and
  // once, the Play install referrer left by the website's join page. Quiet on any failure.
  unawaited(services.inviteLinkService.start());

  // Existing Google users get a session token quietly, once online (spec 030). Never blocks the
  // first frame; offline it simply tries again on the next start or when the connection returns.
  unawaited(services.authService.restoreExistingGoogleSession());
}

Future<FirebaseAnalyticsObserver?> _initFirebase(AppServices services) async {
  try {
    await initialiseFirebase(
      initDefault: () async {
        await Firebase.initializeApp();
      },
      initWithOptions: (FirebaseOptions options) async {
        await Firebase.initializeApp(options: options);
      },
      fallback: bakedInFirebaseOptions,
      // The Android resources did not load on this device but the baked-in options may rescue it:
      // still report it, so we can see how many devices need the fallback.
      onDefaultFailed: (Object error, StackTrace stackTrace) {
        if (!kDebugMode) {
          unawaited(services.errorReportingService.captureError(error, stackTrace, screen: 'firebase_init_resource'));
        }
      },
    );
    await services.analyticsService.initialise();
    return FirebaseAnalyticsObserver(analytics: FirebaseAnalytics.instance);
  } catch (error, stackTrace) {
    if (kDebugMode) {
      debugPrint('Firebase Analytics unavailable (google-services.json missing?): $error');
    }
    // Missing google-services.json is expected in debug/test builds; in a release build it means
    // analytics is silently off for everyone, which is worth knowing about.
    if (!kDebugMode) {
      unawaited(services.errorReportingService.captureError(error, stackTrace, screen: 'firebase_init'));
    }
    return null;
  }
}

/// Root widget: light/dark `FmAppTheme` (following the device setting, or
/// the user's Settings override — spec 014 dark-mode follow-up) + a single
/// `Navigator` stack, rooted at [RootShellPage] (spec 014, T-SL-17) — a
/// 4-tab bottom-nav shell (List / Fridge / Recipes / Settings) wrapping the
/// same Lists-Home-first flow (FR-014) this app has always used. See
/// [RootShellPage]'s own header for how that shell coexists with this
/// single `Navigator`.
class FoodManagerApp extends StatefulWidget {
  const FoodManagerApp({required this.services, this.analyticsObserver, super.key});

  final AppServices services;
  final FirebaseAnalyticsObserver? analyticsObserver;

  @override
  State<FoodManagerApp> createState() => _FoodManagerAppState();
}

class _FoodManagerAppState extends State<FoodManagerApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final VoiceListGapPrompter _voiceListGap =
      VoiceListGapPrompter(services: widget.services, navigatorKey: _navigatorKey);
  final GlobalKey<ScaffoldMessengerState> _messengerKey = GlobalKey<ScaffoldMessengerState>();
  late final AppUpdatePrompter _appUpdate =
      AppUpdatePrompter(service: widget.services.appUpdateService, messengerKey: _messengerKey);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Sends anything still queued from last time, such as leaving a list while offline.
    unawaited(widget.services.householdSyncService.flush());
    // First read of the single source of truth (research.md §7).
    unawaited(widget.services.alexaConnectionService.refresh());
    // Alexa's voice list not being on this phone (reinstall / new phone) blocks with a dialog
    // over any page (issue #93); it needs the Navigator, so it starts after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _voiceListGap.start());
    // A newer build on Play downloads in the background, then a "Restart" bar is offered. Started
    // after the first frame so the bar has somewhere to show; quiet offline or outside a Play install.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _appUpdate.start();
      unawaited(widget.services.appUpdateService.checkForUpdate());
    });
    // First launch: the offer of a guided tour (fresh installs only), then the one-time analytics
    // disclosure (FR-038), one after the other.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(showFirstLaunchIntro(_navigatorKey, widget.services.settingsService, widget.services.guidedTour));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _voiceListGap.dispose();
    _appUpdate.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // A free trial or subscription that ended while the app was in the background ends here.
      widget.services.entitlementService.refresh();
      unawaited(widget.services.entitlementService.syncWithStore());
      unawaited(widget.services.entitlementService.refreshOffer());
      // Debounced so a plain foregrounding doesn't hit the network every single time. This is also
      // how a connect that finished in the Alexa app gets picked up if the user reopens Food
      // Manager without tapping "I've enabled it".
      unawaited(widget.services.alexaConnectionService.maybeRefresh());
      // Catches any household-sync record still queued because it was enqueued offline and no
      // connectivity-restore flush has fired yet (bug #1, 2026-09-26 QA pass).
      unawaited(widget.services.householdSyncService.flush());
      // A build pushed while the app sat in the background is picked up here, not only on a cold start.
      unawaited(widget.services.appUpdateService.checkForUpdate());
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppServices services = widget.services;
    final FirebaseAnalyticsObserver? analyticsObserver = widget.analyticsObserver;
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: services.settingsService.themeModeNotifier,
      builder: (BuildContext context, ThemeMode themeMode, _) {
        return MaterialApp(
          title: 'FoodManager',
          debugShowCheckedModeBanner: false,
          // Every Stitch-redesigned screen/sheet/dialog resolves its own
          // `Theme` against `FmAppTheme.of(Theme.of(context).brightness)`
          // (dark-mode follow-up, 2026-09-18) rather than reading this
          // ambient theme directly — see `FmColorSchemeContext`'s fallback
          // doc comment for why every one of those needs its own local
          // `Theme` at all. The handful of screens not yet migrated to the
          // design system (the Alexa connect/troubleshooting flow) hardcode
          // `AppColors.*` (legacy `theme.dart`) rather than reading the
          // ambient `Theme`, so switching this from the old `buildAppTheme()`
          // to `FmAppTheme` doesn't change how they render.
          theme: FmAppTheme.light(),
          darkTheme: FmAppTheme.dark(),
          themeMode: kDarkModeEnabled ? themeMode : ThemeMode.light,
          navigatorKey: _navigatorKey,
          scaffoldMessengerKey: _messengerKey,
          navigatorObservers: <NavigatorObserver>[
            if (analyticsObserver != null) analyticsObserver,
          ],
          // The guided tour draws above every route, sheets and menus included.
          builder: (BuildContext context, Widget? child) => FmAppDensity(
            size: services.settingsService.itemSizeNotifier,
            child: GuidedTourLayer(tour: services.guidedTour, child: child ?? const SizedBox.shrink()),
          ),
          home: RootShellPage(services: services),
        );
      },
    );
  }
}
