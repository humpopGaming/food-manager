import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/main.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/deep_link_service.dart';
import 'package:food_manager/services/household_repository.dart';

import 'test_support.dart';

class _NoopDeepLinks extends DeepLinkService {
  _NoopDeepLinks() : super.forTest();
  @override
  Stream<Uri> get uriLinkStream => const Stream<Uri>.empty();
  @override
  Future<Uri?> getInitialLink() async => null;
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold() : super();
  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
        email: 'bob@example.com', name: 'Bob', designatedHouseholdId: null,
        designatedListName: null, alexaLinked: true, signedIn: true,
      );
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('a background-resolved reconciliation phase pushes the connect page with the reconciliation card', (tester) async {
    final services = AppServices(
      deepLinkService: _NoopDeepLinks(),
      householdRepositoryOverride: _FakeHousehold(),
    );
    await pumpWithRealIO(tester, FoodManagerApp(services: services));
    expect(find.text('That was a different account'), findsNothing);

    services.alexaConnectionService.lastPreviousGoogleSubject = 'alice@example.com';
    // Cold-resume finalize with an identity mismatch resolves in the background:
    services.alexaConnectionService.flowPhase.value = ConnectFlowPhase.didntFinish;
    // A further phase change must not double-push a second connect page.
    services.alexaConnectionService.flowPhase.value = ConnectFlowPhase.reconciliation;
    await tester.pumpAndSettle();

    expect(find.text('That was a different account'), findsOneWidget);
  });

  testWidgets('does not push when a connect page is already visible', (tester) async {
    final services = AppServices(
      deepLinkService: _NoopDeepLinks(),
      householdRepositoryOverride: _FakeHousehold(),
    );
    await pumpWithRealIO(tester, FoodManagerApp(services: services));

    services.alexaConnectionService.connectFlowVisible = true;
    services.alexaConnectionService.flowPhase.value = ConnectFlowPhase.success;
    await tester.pumpAndSettle();

    expect(find.text('Connected'), findsNothing);
  });
}
