import 'dart:async';

import '../models/shopping_list.dart';
import 'ai_categorization_service.dart';
import 'account_deletion_service.dart';
import 'alexa_connection_service.dart';
import 'analytics_service.dart';
import 'api_config.dart';
import 'category_repository.dart';
import 'connectivity_service.dart';
import 'correction_service.dart';
import 'embedder.dart';
import 'error_reporting_service.dart';
import 'events_client.dart';
import 'google_sign_in_service.dart';
import 'household_repository.dart';
import 'household_sync_service.dart';
import 'invite_service.dart';
import 'list_repository.dart';
import 'membership_service.dart';
import 'onboarding_milestone_tracker.dart';
import 'categorisation_outcome_tracker.dart';
import 'outbox_repository.dart';
import 'session_token_store.dart';
import 'settings_service.dart';
import 'shopping_hub_client.dart';
import 'shopping_list_repository.dart';
import 'voice_link_status_store.dart';

/// A single bundle of app-wide singletons, constructed once in `main()` and
/// threaded down to each page. Keeps the app's plumbing simple (plain
/// constructor injection) without pulling in a state-management package for
/// what is otherwise just a handful of long-lived services.
class AppServices {
  /// [googleSignInService]/[householdRepository]/[embedder] are overridable
  /// purely for tests (e.g. injecting a fake Google identity, a test HTTP
  /// server for the Alexa account-linking endpoints (spec 007), or a fake
  /// Embedder so a widget test exercising drag/drop or list CRUD doesn't pay
  /// the real ONNX isolate's cold-load cost for a correction-recording path
  /// it isn't testing) — every real call site (`main.dart`) uses the no-arg
  /// constructor and gets the real services.
  AppServices({
    GoogleSignInService? googleSignInService,
    HouseholdRepository? householdRepositoryOverride,
    Embedder? embedder,
    SessionTokenStore? sessionTokenStore,
    AnalyticsService? analyticsService,
    AlexaConnectionService? alexaConnectionService,
    ConnectivityService? connectivityService,
    VoiceLinkStatusStore? voiceLinkStatusStore,
    MembershipService? membershipService,
  })  : listRepository = ListRepository(),
        settingsService = SettingsService(),
        _embedder = embedder ?? Embedder(),
        outboxRepository = OutboxRepository(),
        sessionTokenStore = sessionTokenStore ?? SessionTokenStore(),
        googleSignInService = googleSignInService ?? GoogleSignInService() {
    this.analyticsService =
        analyticsService ?? AnalyticsService(settingsService: settingsService);
    onboardingMilestoneTracker = OnboardingMilestoneTracker(settingsService, this.analyticsService);
    categorisationOutcomeTracker = CategorisationOutcomeTracker(this.analyticsService);
    // Built first so every service below can be handed `errorReportingService.report` for the
    // errors it catches and handles. Follows the same consent toggle as analytics.
    errorReportingService = ErrorReportingService(
      outboxRepository: outboxRepository,
      eventsClient: EventsClient(baseUrl: apiBaseUrl),
      isEnabled: settingsService.getAnalyticsEnabled,
    );
    // _embedder must be constructed before correctionService, and
    // AiCategorizationService after both (research.md §9).
    correctionService = CorrectionService(_embedder);
    categoryRepository = CategoryRepository(listRepository);
    householdRepository = householdRepositoryOverride ??
        HouseholdRepository(
          listRepository: listRepository,
          categoryRepository: categoryRepository,
          sessionTokenStore: this.sessionTokenStore,
        );
    aiCategorizationService = AiCategorizationService(
      _embedder,
      correctionService: correctionService,
      onError: errorReportingService.report,
    );
    shoppingHubClient = ShoppingHubClient();
    householdSyncService = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
      listRepository: listRepository,
      onError: errorReportingService.report,
    );
    listRepository.onLocalRename =
        (householdId, name) => unawaited(householdSyncService.enqueueRename(householdId, name));
    listRepository.onLocalDelete = (householdId) => unawaited(householdSyncService.enqueueListDelete(householdId));
    // A freshly (re)established hub connection is this feature's flush
    // trigger (research.md §9), far more direct than 004's timer-only cadence.
    // Reconcile runs only after flush completes (not concurrently) — it
    // overwrites local state with the server's response via `saveAll`, so
    // running it before a pending local add has been flushed would silently
    // drop that add. Reconciling at all recovers a change made by another
    // party while disconnected (e.g. an Alexa voice command) that the hub
    // itself never pushed a snapshot for.
    shoppingHubClient.onConnected = (householdId, repository) {
      unawaited(() async {
        await householdSyncService.flush();
        if (householdId != null && repository != null) {
          final bool accessRevoked = await householdSyncService.reconcile(householdId, repository);
          if (accessRevoked) {
            // This device is no longer a member (spec 016, FR-006) — same
            // "list is gone" effect an explicit `ListDeleted` hub push has;
            // `applyRemoteDelete` already ran inside `reconcile`.
            shoppingHubClient.onListDeleted?.call();
          }
          shoppingHubClient.onReconciled?.call();
        }
      }());
    };
    inviteService = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
    );
    this.alexaConnectionService = alexaConnectionService ??
        AlexaConnectionService(
          householdRepository: householdRepository,
          sessionTokenStore: this.sessionTokenStore,
          analytics: this.analyticsService,
          googleSignInService: this.googleSignInService,
          voiceLinkStatusStore: voiceLinkStatusStore ?? VoiceLinkStatusStore(),
          onError: errorReportingService.report,
        );
    // connectivity_plus reports interface availability, not server reachability — so a return
    // to connectivity also re-checks the Alexa link status (debounced by maybeRefresh) and
    // flushes any household-sync record that was enqueued while offline (bug #1, 2026-09-26 QA
    // pass — enqueueRename/enqueueListDelete already flush immediately, but this catches a
    // record still queued because that immediate attempt failed while offline).
    this.connectivityService = connectivityService ??
        ConnectivityService(onBackOnline: () async {
          await this.alexaConnectionService.maybeRefresh();
          await householdSyncService.flush();
        });
    this.membershipService = membershipService ??
        MembershipService(
          householdRepository: householdRepository,
          connectivityService: this.connectivityService,
          onError: errorReportingService.report,
        );
    accountDeletionService = AccountDeletionService(
      deviceId: () async => (await householdRepository.read()).deviceId,
      sharedLists: () async =>
          (await listRepository.getAllOrdered()).where((ShoppingList l) => l.householdId != null).toList(),
      deleteHousehold: householdRepository.deleteHousehold,
      leaveHousehold: this.membershipService.leave,
      detachList: (String listId) async {
        final String? householdId = (await listRepository.getById(listId)).householdId;
        if (householdId != null) await householdSyncService.discardPendingFor(householdId);
        await listRepository.setHouseholdId(listId, null, null);
      },
      idToken: this.googleSignInService.idToken,
      deleteAccount: householdRepository.deleteAccount,
      signOutLocally: () async {
        await this.googleSignInService.signOut();
        // markSignedOut (not refresh): refresh() would hit /users/me with no token and 401.
        this.alexaConnectionService.markSignedOut();
      },
      isOffline: () => this.connectivityService.isOffline.value,
      onError: errorReportingService.report,
    );
  }

  final ListRepository listRepository;
  late final CategoryRepository categoryRepository;
  final SettingsService settingsService;
  late final CorrectionService correctionService;
  final Embedder _embedder;
  late final AiCategorizationService aiCategorizationService;
  final OutboxRepository outboxRepository;
  late final ErrorReportingService errorReportingService;
  late final HouseholdRepository householdRepository;
  final GoogleSignInService googleSignInService;
  final SessionTokenStore sessionTokenStore;
  late final AnalyticsService analyticsService;
  late final OnboardingMilestoneTracker onboardingMilestoneTracker;
  late final CategorisationOutcomeTracker categorisationOutcomeTracker;
  late final AlexaConnectionService alexaConnectionService;
  late final ConnectivityService connectivityService;
  late final InviteService inviteService;
  late final MembershipService membershipService;
  late final AccountDeletionService accountDeletionService;
  late final ShoppingHubClient shoppingHubClient;
  late final HouseholdSyncService householdSyncService;

  /// Builds a `ShoppingListRepository` scoped to [list], wiring its local
  /// mutation hooks to enqueue household-sync outbox records only when this
  /// specific list is shared (FR-006 — a no-op otherwise, by construction,
  /// since the hooks are simply never assigned for a local-only list).
  ShoppingListRepository shoppingListRepositoryFor(ShoppingList list) {
    final ShoppingListRepository repo = ShoppingListRepository(listId: list.id, listRepository: listRepository);
    final String? householdId = list.householdId;
    if (householdId != null) {
      repo.onLocalAdd = (item) => unawaited(householdSyncService.enqueueAdd(householdId, item));
      repo.onLocalUpdate = (item) => unawaited(householdSyncService.enqueueUpdate(householdId, item));
      repo.onLocalDelete = (id) => unawaited(householdSyncService.enqueueDelete(householdId, id));
    }
    return repo;
  }

  /// Connects the hub for [list] if it's shared — a no-op, no-network call
  /// for a local-only list (FR-006). Call from the page showing [list] when
  /// it opens; call [disconnectHub] when leaving it. Unlike the pre-006
  /// device-wide connection kept alive for the app's whole lifetime, this is
  /// scoped to whichever single shared list is currently on screen.
  Future<void> connectHubFor(ShoppingList list, ShoppingListRepository shoppingListRepository) async {
    final String? householdId = list.householdId;
    if (householdId == null) {
      return;
    }
    final deviceId = (await householdRepository.read()).deviceId;
    await shoppingHubClient.connect(
      householdId: householdId,
      deviceId: deviceId,
      shoppingListRepository: shoppingListRepository,
      listRepository: listRepository,
    );
  }

  Future<void> disconnectHub() => shoppingHubClient.disconnect();
}
