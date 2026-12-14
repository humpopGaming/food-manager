import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/voice_list_gap_dialog.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';

import '../test_support.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  final GoogleAccount _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  GoogleAccount? get currentAccount => _current;
  @override
  Future<GoogleAccount?> signIn() async => _current;
  @override
  Future<void> signOut() async {}
  @override
  Future<String?> idToken() async => 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

/// Alexa is linked to a household ("h-old") that no list on this phone is bound to, until the
/// user designates a list here.
class _FakeHouseholdRepository extends HouseholdRepository {
  bool designated = false;
  String? designatedListId;
  bool noVoiceList = false;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    final bool gap = !designated && !noVoiceList;
    return VoiceLinkStatus(
      email: 'alice@example.com',
      name: 'Alice',
      designatedHouseholdId: gap ? 'h-old' : null,
      designatedListName: gap ? 'Weekly shop' : null,
      alexaLinked: true,
      signedIn: true,
    );
  }

  @override
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    designatedListId = listId;
    designated = true;
    return 'household-999';
  }
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('a blocking dialog appears over any page, cannot be dismissed, and choosing a list clears it',
      (tester) async {
    final _FakeHouseholdRepository household = _FakeHouseholdRepository();
    final AppServices services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      householdRepositoryOverride: household,
    );
    final ShoppingList list =
        await tester.runAsync(() => services.listRepository.create('Groceries')) as ShoppingList;
    final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
    final VoiceListGapPrompter prompter = VoiceListGapPrompter(services: services, navigatorKey: navKey);
    addTearDown(prompter.dispose);

    await pumpWithRealIO(
      tester,
      MaterialApp(navigatorKey: navKey, home: const Scaffold(body: Text('some other page'))),
    );
    await tester.runAsync(() async {
      prompter.start();
      await services.alexaConnectionService.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Alexa's list isn't on this phone"), findsOneWidget);
    expect(find.textContaining('“Weekly shop”'), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('voice-list-gap-choose'))).height, greaterThanOrEqualTo(48));

    // Not dismissible: tapping the barrier and the system back gesture both leave it open.
    await tester.tapAt(const Offset(2, 2));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('voice-list-gap-choose')), findsOneWidget);

    await tester.tap(find.byKey(const Key('voice-list-gap-choose')));
    // Wait for the real I/O rather than a fixed time: a fixed count is too short on a slow runner.
    await settleRealIOUntil(tester, () => find.text('Choose a list for Alexa').evaluate().isNotEmpty);
    expect(find.text('Choose a list for Alexa'), findsOneWidget);
    // Wait for the sheet to finish sliding in before tapping into it.
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Groceries'));
    await settleRealIOUntil(
        tester, () => find.byKey(const Key('voice-list-gap-choose')).evaluate().isEmpty);

    expect(household.designatedListId, list.id);
    expect(find.byKey(const Key('voice-list-gap-choose')), findsNothing);
  });

  testWidgets('no dialog when no voice list is chosen', (tester) async {
    final _FakeHouseholdRepository household = _FakeHouseholdRepository()..noVoiceList = true;
    final AppServices services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      householdRepositoryOverride: household,
    );
    final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
    final VoiceListGapPrompter prompter = VoiceListGapPrompter(services: services, navigatorKey: navKey);
    addTearDown(prompter.dispose);

    await pumpWithRealIO(
      tester,
      MaterialApp(navigatorKey: navKey, home: const Scaffold(body: Text('some other page'))),
    );
    await tester.runAsync(() async {
      prompter.start();
      await services.alexaConnectionService.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('voice-list-gap-choose')), findsNothing);
  });
}
