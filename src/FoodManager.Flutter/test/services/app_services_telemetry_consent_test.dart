import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/outbox_record.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/outbox_repository.dart';

import '../test_support.dart';

/// Spec 033 US2-6: the two consents are separate. A record without its consent is dropped unsent; one
/// with it is tried, and here (no connection) stays queued.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(createTempDocumentsDir);

  Future<(List<String>, int)> flushed({required bool analytics, required bool sharing}) async {
    int tried = 0;
    final AppServices services = AppServices(telemetryHttpOverride: () {
      tried++;
      throw const SocketException('offline');
    });
    await services.settingsService.setAnalyticsEnabled(analytics);
    await services.settingsService.setShareCategorisationNames(sharing);
    // The one without consent first: a failed send stops the pass, so nothing after it is looked at.
    await services.outboxRepository
        .enqueue(sharing ? OutboxRepository.categorisationOutcomeType : OutboxRepository.sharedNameType, <String, dynamic>{});
    await services.outboxRepository
        .enqueue(sharing ? OutboxRepository.sharedNameType : OutboxRepository.categorisationOutcomeType, <String, dynamic>{});

    await services.categorisationTelemetrySender.flush();
    return (<String>[for (final OutboxRecord r in await services.outboxRepository.list()) r.type], tried);
  }

  test('sharing on, analytics off: only the name is sent', () async {
    final (List<String> left, int tried) = await flushed(analytics: false, sharing: true);
    expect(left, <String>[OutboxRepository.sharedNameType]);
    expect(tried, 1);
  });

  test('analytics on, sharing off: only the outcome is sent', () async {
    final (List<String> left, int tried) = await flushed(analytics: true, sharing: false);
    expect(left, <String>[OutboxRepository.categorisationOutcomeType]);
    expect(tried, 1);
  });
}
