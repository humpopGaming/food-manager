import 'dart:async';
import 'dart:io' show HttpClient;

import '../models/categorisation_suggestion.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import 'ai_categorization_service.dart';
import 'account_deletion_service.dart';
import 'alexa_connection_service.dart';
import 'analytics_service.dart';
import 'api_config.dart';
import 'auth_api.dart';
import 'auth_service.dart';
import 'category_repository.dart';
import 'connectivity_service.dart';
import 'correction_service.dart';
import 'embedder.dart';
import 'ads_service.dart';
import 'app_update_service.dart';
import 'entitlement_service.dart';
import 'play_billing_provider.dart';
import 'error_reporting_service.dart';
import 'events_client.dart';
import 'feature_tips_service.dart';
import 'google_sign_in_service.dart';
import 'guided_tour_service.dart';
import 'household_repository.dart';
import 'household_sync_service.dart';
import 'invite_link_service.dart';
import 'invite_service.dart';
import 'list_repository.dart';
import 'membership_service.dart';
import 'onboarding_milestone_tracker.dart';
import 'categorisation_telemetry_sender.dart';
import 'categorisation_telemetry_service.dart';
import 'outbox_repository.dart';
import 'purchase_history_service.dart';
import 'recipe_category_service.dart';
import 'directions_fetcher.dart';
import 'http_my_recipes_repository.dart';
import 'http_recipe_source.dart';
import 'page_fetcher.dart';
import 'recipe_api_client.dart';
import 'meal_plan_generator.dart';
import 'meal_planner_controller.dart';
import 'planner_repository.dart';
import 'recipe_importer.dart';
import 'recipe_to_list_service.dart';
import 'my_recipes_repository.dart';
import 'recipe_service.dart';
import 'session_token_store.dart';
import 'settings_service.dart';
import 'signed_in_account_store.dart';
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
    HouseholdSyncService? householdSyncServiceOverride,
    EntitlementService? entitlementService,
    AdsService? adsService,
    AppUpdateService? appUpdateService,
    InviteLinkService? inviteLinkService,
    PurchaseHistoryService? purchaseHistoryService,
    RecipeCategoryService? recipeCategoryService,
    RecipeSource? recipeSource,
    MyRecipesRepository? myRecipesRepository,
    DirectionsFetcher? directionsFetcher,
    RecipeImporter? recipeImporter,
    RecipeToListService? recipeToListService,
    PlannerRepository? plannerRepository,
    AuthService? authService,
    String? authBaseUrl,
    Duration? categorisationObservationWindow,
    HttpClient Function()? telemetryHttpOverride,
  })  : listRepository = ListRepository(),
        settingsService = SettingsService(),
        _embedder = embedder ?? Embedder(),
        outboxRepository = OutboxRepository(),
        sessionTokenStore = sessionTokenStore ?? SessionTokenStore(),
        googleSignInService = googleSignInService ?? GoogleSignInService() {
    this.analyticsService = analyticsService ?? AnalyticsService(settingsService: settingsService);
    onboardingMilestoneTracker = OnboardingMilestoneTracker(settingsService, this.analyticsService);
    guidedTour = GuidedTourService(this.analyticsService);
    // Built first so every service below can be handed `errorReportingService.report` for the
    // errors it catches and handles. Follows the same consent toggle as analytics.
    errorReportingService = ErrorReportingService(
      outboxRepository: outboxRepository,
      eventsClient: EventsClient(baseUrl: apiBaseUrl),
      isEnabled: settingsService.getAnalyticsEnabled,
    );
    // The single paywall gate (premium plan, phase 1). A release build is always real Play
    // Billing; debug and test builds keep the free stand-in (`defaultPurchaseProvider`).
    this.entitlementService = entitlementService ??
        EntitlementService(
          provider: defaultPurchaseProvider(),
          settings: settingsService,
          onError: errorReportingService.report,
        );
    // Consent and the ad banner for free users; a no-op in debug builds and tests (`defaultAdsPlatform`).
    this.adsService = adsService ?? AdsService(onError: errorReportingService.report);
    this.appUpdateService = appUpdateService ?? AppUpdateService(onError: errorReportingService.report);
    // Invite links (open-testing feedback): reads App Links and, once, the Play install referrer.
    this.inviteLinkService = inviteLinkService ?? InviteLinkService(onError: errorReportingService.report);
    // Browse and the user's own recipes and favourites live on the server (#76); the fixture-backed
    // FakeRecipeSource and the in-memory repository are test overrides only.
    final RecipeApiClient recipeApi = RecipeApiClient(baseUrl: apiBaseUrl);
    this.recipeSource = recipeSource ?? HttpRecipeSource(client: recipeApi, onError: errorReportingService.report);
    myRecipes = myRecipesRepository ??
        HttpMyRecipesRepository(
          client: recipeApi,
          sessionToken: this.sessionTokenStore.readSessionToken,
          local: JsonMyRecipesRepository(onError: errorReportingService.report),
          onError: errorReportingService.report,
        );
    // The meal planner: the account's plans, picked from the user's own recipes (#75).
    mealPlanner = MealPlannerController(
      repository: plannerRepository ??
          HttpPlannerRepository(
            client: recipeApi,
            sessionToken: this.sessionTokenStore.readSessionToken,
            onError: errorReportingService.report,
          ),
      recipes: myRecipes,
      generator: MealPlanGenerator(),
      onError: errorReportingService.report,
    );
    directions = directionsFetcher ?? HttpDirectionsFetcher(onError: errorReportingService.report);
    this.recipeImporter = recipeImporter ??
        RecipeImporter(
          pages: HttpPageFetcher(errorArea: 'recipes.import', onError: errorReportingService.report),
          onError: errorReportingService.report,
        );
    this.purchaseHistoryService =
        purchaseHistoryService ?? PurchaseHistoryService(onError: errorReportingService.report);
    recipeCategories = recipeCategoryService ?? RecipeCategoryService(onError: errorReportingService.report);
    unawaited(recipeCategories.hydrate());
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
    // Sign-in (spec 030). [authBaseUrl] is a test seam: pointing it at a closed port makes every
    // sign-in call fail like a phone with no signal (the app uses dart:io HttpClient, not an
    // injectable http.Client, so the base URL is the seam).
    this.authService = authService ??
        AuthService(
          api: AuthApi(baseUrl: authBaseUrl ?? apiBaseUrl),
          sessionTokenStore: this.sessionTokenStore,
          googleSignIn: this.googleSignInService,
          accountStore: SignedInAccountStore(),
          deviceId: () async => (await householdRepository.read()).deviceId,
          onError: errorReportingService.report,
        );
    // The recipes belong to the account: signing out (or deleting it) forgets this device's copy,
    // and signing in brings the account's copy down.
    this.authService.account.addListener(() {
      final bool signedIn = this.authService.account.value != null;
      unawaited(signedIn ? myRecipes.refresh() : myRecipes.clearLocal());
      // The planner is account data too: forget it on sign-out, read the new account's on sign-in.
      if (signedIn) {
        unawaited(mealPlanner.load());
      } else {
        mealPlanner.reset();
      }
    });
    aiCategorizationService = AiCategorizationService(
      _embedder,
      correctionService: correctionService,
      onError: errorReportingService.report,
    );
    // Categorisation quality data (spec 033): recorded on the device, delivered in the background.
    categorisationTelemetrySender = CategorisationTelemetrySender(
      outbox: outboxRepository,
      client: EventsClient(baseUrl: apiBaseUrl, httpClientFactory: telemetryHttpOverride),
      allowed: (String type) async => type == OutboxRepository.sharedNameType
          ? await settingsService.getShareCategorisationNames()
          : await settingsService.getAnalyticsEnabled(),
      onError: errorReportingService.report,
    );
    categorisationTelemetryService = CategorisationTelemetryService(
      analytics: this.analyticsService,
      settings: settingsService,
      outbox: outboxRepository,
      listRepository: listRepository,
      categories: categoryRepository.getAll,
      correctionCount: () async => (await correctionService.getAll()).length,
      observationWindow: categorisationObservationWindow ?? const Duration(minutes: 2),
      onError: errorReportingService.report,
      onEnqueued: categorisationTelemetrySender.kick,
    );
    // "Add to shopping list" on a recipe (#76): which list, what is already on it, and the add itself,
    // through the same Categorise-and-save path as an Item typed on the list.
    recipeToList = recipeToListService ??
        RecipeToListService(
          lists: listRepository.getAllOrdered,
          categories: categoryRepository.getAll,
          categorise: aiCategorizationService.suggestCategory,
          repositoryFor: shoppingListRepositoryFor,
          voiceHouseholdId: () => this.alexaConnectionService.status.value?.designatedHouseholdId,
          settings: settingsService,
          onError: errorReportingService.report,
        );
    householdSyncService = householdSyncServiceOverride ??
        HouseholdSyncService(
          outboxRepository: outboxRepository,
          householdRepository: householdRepository,
          listRepository: listRepository,
          onError: errorReportingService.report,
          suggestVoiceItem: (String name) async =>
              aiCategorizationService.suggestWithDetails(name, await categoryRepository.getAll()),
          onVoiceItemSuggested: (String listId, ShoppingItem item, CategorisationResult result) =>
              categorisationTelemetryService.itemAdded(listId, item, result, addPath: AddPath.voiceSync),
        );
    listRepository.onLocalRename =
        (householdId, name) => unawaited(householdSyncService.enqueueRename(householdId, name));
    listRepository.onLocalDelete = (householdId) => unawaited(householdSyncService.enqueueListDelete(householdId));
    inviteService = InviteService(
      householdRepository: householdRepository,
      listRepository: listRepository,
      categoryRepository: categoryRepository,
      sendPending: () => householdSyncService.flush(),
      onJoined: (String householdId) => householdSyncService.cancelPendingLeave(householdId),
    );
    this.alexaConnectionService = alexaConnectionService ??
        AlexaConnectionService(
          householdRepository: householdRepository,
          sessionTokenStore: this.sessionTokenStore,
          analytics: this.analyticsService,
          googleSignInService: this.googleSignInService,
          authService: this.authService,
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
          // An existing Google user who could not get a session token while offline gets it now.
          await this.authService.restoreExistingGoogleSession();
          await this.alexaConnectionService.maybeRefresh();
          await householdSyncService.flush();
          categorisationTelemetrySender.kick();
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
        await this.authService.signOut();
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
  late final EntitlementService entitlementService;
  late final AdsService adsService;
  late final InviteLinkService inviteLinkService;

  /// Where the Recipes tab gets its recipes (#76). Overridable in tests.
  late final RecipeSource recipeSource;

  /// The user's favourite recipes (and, later, their own), kept on the device. Overridable in tests.
  late final MyRecipesRepository myRecipes;

  /// Fetches a recipe's directions from its source page when the user asks (#76). Overridable in tests.
  late final DirectionsFetcher directions;
  late final RecipeImporter recipeImporter;
  late final RecipeToListService recipeToList;
  late final MealPlannerController mealPlanner;

  /// On-device add history behind the premium smart item suggestions (#77). Never leaves the device.
  late final PurchaseHistoryService purchaseHistoryService;

  /// The user's recipe categories (the filter chips on My recipes), kept on the device.
  late final RecipeCategoryService recipeCategories;
  late final HouseholdRepository householdRepository;
  final GoogleSignInService googleSignInService;
  final SessionTokenStore sessionTokenStore;
  late final AnalyticsService analyticsService;
  late final OnboardingMilestoneTracker onboardingMilestoneTracker;

  /// The guided tour (first launch, or Settings → How Food Manager works).
  late final GuidedTourService guidedTour;

  /// Tips for features the user has never used; hydrated in `main.dart`.
  final FeatureTipsService featureTips = FeatureTipsService();
  late final CategorisationTelemetryService categorisationTelemetryService;
  late final CategorisationTelemetrySender categorisationTelemetrySender;
  late final AlexaConnectionService alexaConnectionService;
  late final AuthService authService;
  late final ConnectivityService connectivityService;

  /// Background download of a newer build from Play, then a "Restart" bar (`AppUpdatePrompter`).
  late final AppUpdateService appUpdateService;
  late final InviteService inviteService;
  late final MembershipService membershipService;
  late final AccountDeletionService accountDeletionService;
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

  /// Starts delivering categorisation quality records and resolves the suggestions whose
  /// observation window passed while the app was closed (spec 033). Called once, by `main()`.
  Future<void> startTelemetry() {
    categorisationTelemetrySender.startAutomaticFlushing();
    return categorisationTelemetryService.start();
  }

  /// Pulls [list]'s authoritative server state into the local copy — a
  /// no-op, no-network call for a local-only list (FR-006). Replaces the old
  /// SignalR-hub-triggered reconcile (spec 006/016): the hub could never
  /// actually connect against the AWS Lambda + HTTP API Gateway backend (no
  /// WebSocket-capable API Gateway exists — a live push connection isn't
  /// something Lambda's request/response model supports without dedicated
  /// infra), so the app silently never recovered a change made by another
  /// party (e.g. an Alexa voice command, or another device) — found
  /// 2026-09-29. This is called from the page showing [list] on open, on a
  /// periodic timer while it's on screen, on app resume, and on
  /// pull-to-refresh.
  ///
  /// Flush runs first and is never concurrent with reconcile — reconcile
  /// overwrites local state with the server's response via `saveAll`, so
  /// running it before a pending local add has been flushed would silently
  /// drop that add. Returns whether this device's access to the list was
  /// revoked (owner removed it) — the caller should then treat the list as
  /// gone, matching the old `ListDeleted` push's effect.
  ///
  /// Voice Items that arrive Uncategorised are categorised afterwards, by
  /// `HouseholdSyncService.categoriseVoiceItems`, once the caller has shown
  /// the synced list.
  /// Leaves a list someone else shared. This device's copy goes at once; the server is told behind,
  /// from the outbox, and retried until it hears — so it works offline and never keeps the user
  /// waiting.
  Future<void> leaveSharedList(String householdId) async {
    await householdSyncService.enqueueLeave(householdId);
    await listRepository.applyRemoteDelete(householdId);
    unawaited(householdSyncService.flush().catchError(
        (Object error, StackTrace stack) => errorReportingService.report(error, stack, 'membership.leave')));
  }

  Future<SyncOutcome> syncListWithServer(String householdId, ShoppingListRepository shoppingListRepository) async {
    await householdSyncService.flush();
    return householdSyncService.reconcile(householdId, shoppingListRepository);
  }

  /// The way back for a phone the server no longer recognises (spec 036, FR-003): every shared list
  /// on this phone becomes local, keeping its Items, its queued changes are dropped, and the phone
  /// takes a new identity. Needs no connection. Lists are detached first, so a half-finished run
  /// leaves the phone still rejected and able to try again.
  Future<void> reconnectWithNewIdentity() async {
    for (final ShoppingList list in await listRepository.getAllOrdered()) {
      final String? householdId = list.householdId;
      if (householdId == null) continue;
      await householdSyncService.discardPendingFor(householdId);
      await listRepository.setHouseholdId(list.id, null, null);
    }
    await householdRepository.resetIdentity();
  }
}
