import 'dart:async';

import '../models/household_info.dart';
import 'ai_categorization_service.dart';
import 'api_config.dart';
import 'category_repository.dart';
import 'correction_service.dart';
import 'embedder.dart';
import 'error_reporting_service.dart';
import 'events_client.dart';
import 'household_repository.dart';
import 'household_sync_service.dart';
import 'invite_service.dart';
import 'outbox_repository.dart';
import 'settings_service.dart';
import 'shopping_hub_client.dart';
import 'shopping_list_repository.dart';

/// A single bundle of app-wide singletons, constructed once in `main()` and
/// threaded down to each tab page. Keeps the app's plumbing simple (plain
/// constructor injection) without pulling in a state-management package for
/// what is otherwise just a handful of long-lived services.
class AppServices {
  AppServices()
      : shoppingListRepository = ShoppingListRepository(),
        settingsService = SettingsService(),
        correctionService = CorrectionService(),
        _embedder = Embedder(),
        outboxRepository = OutboxRepository(),
        householdRepository = HouseholdRepository() {
    categoryRepository = CategoryRepository(shoppingListRepository);
    aiCategorizationService = AiCategorizationService(_embedder);
    errorReportingService = ErrorReportingService(
      outboxRepository: outboxRepository,
      eventsClient: EventsClient(baseUrl: apiBaseUrl),
    );
    shoppingHubClient = ShoppingHubClient(shoppingListRepository: shoppingListRepository);
    householdSyncService = HouseholdSyncService(
      outboxRepository: outboxRepository,
      householdRepository: householdRepository,
    );
    shoppingListRepository.onLocalAdd = (item) => unawaited(householdSyncService.enqueueAdd(item));
    shoppingListRepository.onLocalUpdate = (item) => unawaited(householdSyncService.enqueueUpdate(item));
    shoppingListRepository.onLocalDelete = (id) => unawaited(householdSyncService.enqueueDelete(id));
    // A freshly (re)established hub connection is this feature's flush
    // trigger (research.md §9), far more direct than 004's timer-only cadence.
    shoppingHubClient.onConnected = () => unawaited(householdSyncService.flush());
    inviteService = InviteService(
      householdRepository: householdRepository,
      shoppingListRepository: shoppingListRepository,
      categoryRepository: categoryRepository,
      // The moment a list is first shared (share or join), start the live
      // hub connection — never before, preserving FR-006 (T036).
      onHouseholdEstablished: (String householdId) => unawaited(
        _connectHub(householdId),
      ),
    );
  }

  final ShoppingListRepository shoppingListRepository;
  late final CategoryRepository categoryRepository;
  final SettingsService settingsService;
  final CorrectionService correctionService;
  final Embedder _embedder;
  late final AiCategorizationService aiCategorizationService;
  final OutboxRepository outboxRepository;
  late final ErrorReportingService errorReportingService;
  final HouseholdRepository householdRepository;
  late final InviteService inviteService;
  late final ShoppingHubClient shoppingHubClient;
  late final HouseholdSyncService householdSyncService;

  /// Connects the hub at app launch if this device already belongs to a
  /// household — a no-op, no-network call for a list that has never been
  /// shared (FR-006).
  Future<void> startHubIfShared() async {
    final HouseholdInfo info = await householdRepository.read();
    if (info.householdId != null) {
      await _connectHub(info.householdId!);
    }
  }

  Future<void> _connectHub(String householdId) async {
    final HouseholdInfo info = await householdRepository.read();
    await shoppingHubClient.connect(householdId: householdId, deviceId: info.deviceId);
  }
}
