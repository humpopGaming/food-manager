import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'pages/alexa_connect_flow.dart';
import 'pages/analytics_disclosure.dart';
import 'pages/lists_home_page.dart';
import 'services/alexa_connection_service.dart';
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
    // Connect outcomes must surface even when the OS killed the app during the Alexa hop and the
    // originating AlexaConnectFlowPage is gone (SC-005). When the service resolves a link in the
    // background, route the phase to a freshly pushed connect page.
    widget.services.alexaConnectionService.flowPhase.addListener(_onFlowPhaseChanged);
    // First read of the single source of truth (research.md §7) — but only when the cold start was
    // NOT launched by the /alexa/linked App Link. On that path handleIncomingLink → _finalize →
    // refresh() runs the authoritative read; a parallel standalone refresh would read the session
    // token before _finalize writes it, 401, and clobber the just-confirmed status (Workstream C).
    unawaited(() async {
      final bool hadLink = await _consumeInitialLink();
      if (!hadLink) await widget.services.alexaConnectionService.refresh();
    }());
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

  /// Returns whether it dispatched an `/alexa/linked` link (which itself triggers the authoritative
  /// status refresh via `_finalize`), so the caller can skip the standalone cold-start refresh.
  Future<bool> _consumeInitialLink() async {
    final Uri? uri = await widget.services.deepLinkService.getInitialLink();
    if (uri == null) return false;
    return _dispatchIncomingLink(uri);
  }

  bool _dispatchIncomingLink(Uri uri) {
    if (uri.path == '/alexa/linked' || uri.path.endsWith('/alexa/linked')) {
      unawaited(widget.services.alexaConnectionService.handleIncomingLink(uri));
      return true;
    }
    return false;
  }

  static const Set<ConnectFlowPhase> _surfacingPhases = <ConnectFlowPhase>{
    ConnectFlowPhase.reconciliation,
    ConnectFlowPhase.success,
    ConnectFlowPhase.didntFinish,
  };

  void _onFlowPhaseChanged() {
    final AlexaConnectionService service = widget.services.alexaConnectionService;
    if (!_surfacingPhases.contains(service.flowPhase.value)) return;
    // A connect page is already mounted and rendering this phase itself — nothing to do.
    if (service.connectFlowVisible) return;
    final NavigatorState? nav = _navigatorKey.currentState;
    if (nav == null) return;
    service.connectFlowVisible = true; // guard against a second push before the page mounts
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => AlexaConnectFlowPage(
          connectionService: service,
          analytics: widget.services.analyticsService,
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.services.alexaConnectionService.flowPhase.removeListener(_onFlowPhaseChanged);
    unawaited(_linkSub?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_handleResume());
    }
  }

  Future<void> _handleResume() async {
    // The resume-poll is the SC-003 guarantee — a killed Alexa app or a dropped deep link still
    // resolves within 30s of the app next becoming active. Await it FIRST: it refreshes status
    // internally on success, and a parallel refresh() completing later would overwrite the
    // just-finalized connect with the stale pre-link state (Workstream C).
    final bool finalized = await widget.services.alexaConnectionService.onAppResumed();
    if (!finalized) {
      // Debounced so a plain foregrounding doesn't hit the network every single time.
      await widget.services.alexaConnectionService.maybeRefresh();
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
