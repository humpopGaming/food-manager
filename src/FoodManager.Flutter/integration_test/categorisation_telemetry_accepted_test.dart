import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/outbox_record.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/models/categorisation_suggestion.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/categorisation_telemetry_sender.dart';
import 'package:food_manager/services/events_client.dart';
import 'package:food_manager/services/shopping_list_repository.dart';
import 'package:food_manager/services/outbox_repository.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The records this app build makes are accepted by the API in `API_BASE_URL` (spec 033, issue #156).
///
/// Uses no Development-only endpoint, so unlike `categorisation_quality_data_richer_test.dart` it also
/// runs against the deployed dev API: route, table and permissions included. It leaves one test
/// record of each kind there. Never point it at prod.
const String _apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'https://10.0.2.2:5001');
const String _frozenId = '00000000-0005-0005-0005-000000000000';

/// What the list page does when "Oat Milk 2L" is added and then moved to Frozen.
Future<void> _addAndCorrect(AppServices services) async {
  final ShoppingList list = (await services.listRepository.getAllOrdered()).first;
  final List<Category> categories = await services.categoryRepository.getAll();
  final CategorisationResult result =
      await services.aiCategorizationService.suggestWithDetails('Oat Milk 2L', categories);
  final DateTime now = DateTime.now().toUtc();
  final ShoppingItem item = await ShoppingListRepository(listId: list.id, listRepository: services.listRepository).add(
        ShoppingItem(id: '', name: 'Oat Milk 2L', categoryId: result.categoryId, createdAt: now, updatedAt: now),
      );
  await services.categorisationTelemetryService.itemAdded(list.id, item, result);
  await services.categorisationTelemetryService
      .itemMoved(list.id, item, fromCategoryId: result.categoryId, toCategoryId: _frozenId);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('the API accepts the outcome and the shared name of a corrected Item', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final Directory root = await getTemporaryDirectory();
    PathProviderPlatform.instance = _FreshDirPathProvider(await root.createTemp('fm_catq_accept_'));

    // No connection for the app's own sender, so its records stay queued and can be sent one by one below.
    final AppServices services = AppServices(
      categorisationObservationWindow: const Duration(minutes: 1),
      telemetryHttpOverride: () => throw const SocketException('offline (test)'),
    );
    await services.startTelemetry();
    addTearDown(() {
      services.categorisationTelemetryService.dispose();
      services.categorisationTelemetrySender.dispose();
    });
    await services.categorisationTelemetryService.setShareNames(true);
    await _addAndCorrect(services);

    final List<OutboxRecord> queued = await services.outboxRepository.list();
    final EventsClient client = EventsClient(baseUrl: _apiBaseUrl);
    final OutboxRecord outcome = queued.singleWhere((r) => r.type == OutboxRepository.categorisationOutcomeType);
    final OutboxRecord name = queued.singleWhere((r) => r.type == OutboxRepository.sharedNameType);
    expect(name.payload['name'], 'Oat Milk 2L');

    expect(await client.sendWithResult(outcome.type, outcome.payload), DeliveryResult.delivered);
    expect(await client.postJson(CategorisationTelemetrySender.sharedNamesPath, name.payload), DeliveryResult.delivered);
    // The answers above mean "checked and stored", not "anything goes": /events takes any other type unchecked.
    expect(
      await client.sendWithResult(outcome.type, <String, dynamic>{...outcome.payload, 'outcome': 'nonsense'}),
      DeliveryResult.rejected,
    );
    expect(
      await client.postJson(
          CategorisationTelemetrySender.sharedNamesPath, <String, dynamic>{...name.payload, 'name': ' <b>x</b> '}),
      DeliveryResult.rejected,
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}

class _FreshDirPathProvider extends PathProviderPlatform {
  _FreshDirPathProvider(this._dir);
  final Directory _dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => _dir.path;

  @override
  Future<String?> getTemporaryPath() async => _dir.path;
}
