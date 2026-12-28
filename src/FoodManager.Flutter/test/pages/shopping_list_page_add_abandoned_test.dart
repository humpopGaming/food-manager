import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/models/shopping_list.dart';

import '../test_support.dart';

/// Spec 018 add_abandoned — regression test for a bug found on a real device
/// (2026-09-22): Flutter does not automatically unfocus a `TextField` just
/// because the user taps elsewhere on screen, so without an explicit
/// tap-to-dismiss handler on the page, `FmAddItemBar`'s focus-loss-based
/// `onAbandon` could never actually fire from an ordinary "typed something,
/// tapped away" gesture. `ShoppingListPage` now wraps its body in a
/// `GestureDetector` that calls `FocusScope.of(context).unfocus()`.
class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

class _RecordingSink implements AnalyticsSink {
  final List<({String name, Map<String, Object?> params})> events = <({String name, Map<String, Object?> params})>[];

  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async =>
      events.add((name: name, params: parameters));

  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('tapping outside the add-item field after typing fires add_abandoned', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    final _RecordingSink sink = _RecordingSink();
    await tester.runAsync(() async {
      final AnalyticsService analytics = AnalyticsService(settingsService: SettingsService(), sink: sink);
      services = AppServices(embedder: _NullEmbedder(), analyticsService: analytics);
      list = (await services.listRepository.getAllOrdered()).first;
    });
    addTearDown(services.categorisationTelemetryService.dispose);
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'Mi');
    await tester.pump();

    // Tap an empty area of the list body — not the add bar, not the submit button.
    await tester.tapAt(const Offset(200, 100));
    await tester.pump();

    expect(sink.events.map((e) => e.name), contains('add_abandoned'));
  });

  testWidgets('tapping outside without having typed anything does not fire add_abandoned '
      '(field never gained focus)', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    final _RecordingSink sink = _RecordingSink();
    await tester.runAsync(() async {
      final AnalyticsService analytics = AnalyticsService(settingsService: SettingsService(), sink: sink);
      services = AppServices(embedder: _NullEmbedder(), analyticsService: analytics);
      list = (await services.listRepository.getAllOrdered()).first;
    });
    addTearDown(services.categorisationTelemetryService.dispose);
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await tester.tapAt(const Offset(200, 100));
    await tester.pump();

    expect(sink.events.map((e) => e.name), isNot(contains('add_abandoned')));
  });
}
