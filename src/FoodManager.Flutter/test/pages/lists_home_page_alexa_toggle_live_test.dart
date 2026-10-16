import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';

import '../test_support.dart';

/// The reported bug: Settings says Alexa is connected, but in the list's Edit List sheet the "Sync with
/// Amazon Alexa" switch would not turn on — nothing changed on screen, and the failure (the server had
/// no such list) was only ever shown in a snackbar hidden behind the sheet.

class _FakeGoogleAuthClient implements GoogleAuthClient {
  final GoogleAccount _account = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  GoogleAccount? get currentAccount => _account;
  @override
  Future<GoogleAccount?> signIn() async => _account;
  @override
  Future<void> signOut() async {}
  @override
  Future<String?> idToken() async => 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _account;
}

/// Connected to Alexa, no voice list chosen yet — what Settings shows as "Connected".
class _ConnectedHousehold extends HouseholdRepository {
  _ConnectedHousehold({this.designateError});

  Object? designateError;
  String? designated;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
        email: 'alice@example.com',
        name: 'Alice',
        designatedHouseholdId: designated,
        designatedListName: designated == null ? null : 'My List',
        alexaLinked: true,
        signedIn: true,
      );

  @override
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    final Object? error = designateError;
    if (error != null) throw error;
    return designated = 'household-for-$listId';
  }
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
}

Future<AppServices> _open(WidgetTester tester, _ConnectedHousehold household) async {
  final AppServices services = AppServices(
    googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
    householdRepositoryOverride: household,
  );
  await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));
  // Prime the single source of truth the way the app's background refresh would.
  await tester.runAsync(() => services.alexaConnectionService.refresh());
  await tester.pump();
  await _doubleTap(tester, find.text('My List'));
  await settleRealIO(tester);
  return services;
}

void main() {
  setUp(createTempDocumentsDir);

  const Key toggleKey = Key('fm-edit-list-alexa-toggle');

  testWidgets('connected with no list chosen: turning the switch on flips it and shows the synced state',
      (tester) async {
    await _open(tester, _ConnectedHousehold());
    expect(tester.widget<Switch>(find.byKey(toggleKey)).value, isFalse);
    expect(find.text('Connected — not yet chosen as your Alexa list.'), findsOneWidget);

    await tester.ensureVisible(find.byKey(toggleKey));
    await tester.tap(find.byKey(toggleKey));
    await settleRealIO(tester);

    expect(tester.widget<Switch>(find.byKey(toggleKey)).value, isTrue);
    expect(find.text('Synced via alice@example.com.'), findsOneWidget);
  });

  testWidgets('when the server refuses (404), the sheet says so itself and the switch stays off', (tester) async {
    await _open(tester, _ConnectedHousehold(designateError: HouseholdRequestException(statusCode: 404, body: '')));

    await tester.ensureVisible(find.byKey(toggleKey));
    await tester.tap(find.byKey(toggleKey));
    await settleRealIO(tester);

    expect(find.byKey(const Key('fm-edit-list-alexa-error')), findsOneWidget);
    expect(find.textContaining('(404)'), findsOneWidget);
    expect(tester.widget<Switch>(find.byKey(toggleKey)).value, isFalse);
  });

  testWidgets('after a failure the switch can be tried again, and a success clears the message', (tester) async {
    final _ConnectedHousehold household =
        _ConnectedHousehold(designateError: HouseholdRequestException(statusCode: 503, body: ''));
    await _open(tester, household);

    await tester.ensureVisible(find.byKey(toggleKey));
    await tester.tap(find.byKey(toggleKey));
    await settleRealIO(tester);
    expect(find.byKey(const Key('fm-edit-list-alexa-error')), findsOneWidget);
    expect(tester.widget<Switch>(find.byKey(toggleKey)).onChanged, isNotNull);

    household.designateError = null; // the server recovers
    await tester.tap(find.byKey(toggleKey));
    await settleRealIO(tester);

    expect(find.byKey(const Key('fm-edit-list-alexa-error')), findsNothing);
    expect(tester.widget<Switch>(find.byKey(toggleKey)).value, isTrue);
  });
}
