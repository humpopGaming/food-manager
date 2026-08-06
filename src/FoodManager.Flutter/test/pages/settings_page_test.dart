import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/settings_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  _FakeGoogleAuthClient({GoogleAccount? initialAccount}) : _current = initialAccount;

  GoogleAccount? _current;
  String? tokenToReturn = 'fake-id-token';

  @override
  GoogleAccount? get currentAccount => _current;

  @override
  Future<GoogleAccount?> signIn() async {
    _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
    return _current;
  }

  @override
  Future<void> signOut() async {
    _current = null;
  }

  @override
  Future<String?> idToken() async => tokenToReturn;

  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

/// Overrides the network-calling methods so these widget tests never touch
/// real sockets — `fetchVoiceLinkStatus`/`disconnectAlexa` resolve instantly
/// with canned data, which is compatible with `testWidgets`' fake-time zone
/// (unlike a real `HttpClient` round trip, which needs the `runAsync`/
/// `HttpOverrides`-lifting dance `household_repository_test.dart` uses for
/// its own, non-widget, tests of the real implementation).
class _FakeHouseholdRepository extends HouseholdRepository {
  _FakeHouseholdRepository({this.status});

  VoiceLinkStatus? status;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => status!;

  @override
  Future<void> disconnectAlexa(String googleIdToken) async {}
}

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
      appName: 'Food Manager',
      packageName: 'com.foodmanager.app',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  testWidgets('signed out shows a "Sign in with Google" row', (tester) async {
    final AppServices services = AppServices(googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()));
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.text('Disconnect Alexa'), findsNothing);
  });

  testWidgets('signed in with no voice list yet shows a prompt', (tester) async {
    final AppServices services = AppServices(
      googleSignInService: GoogleSignInService(
        client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice')),
      ),
      householdRepositoryOverride: _FakeHouseholdRepository(
        status: VoiceLinkStatus(
          email: 'alice@example.com',
          name: 'Alice',
          designatedHouseholdId: null,
          designatedListName: null,
          alexaLinked: false,
        ),
      ),
    );

    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    expect(find.text('Sign in with Google'), findsNothing);
    expect(find.textContaining('alice@example.com'), findsOneWidget);
    expect(find.textContaining('list'), findsWidgets);
    expect(find.text('Disconnect Alexa'), findsNothing);
  });

  testWidgets('signed in with a designated list shows its name and a Disconnect Alexa control', (tester) async {
    final AppServices services = AppServices(
      googleSignInService: GoogleSignInService(
        client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice')),
      ),
      householdRepositoryOverride: _FakeHouseholdRepository(
        status: VoiceLinkStatus(
          email: 'alice@example.com',
          name: 'Alice',
          designatedHouseholdId: 'household-1',
          designatedListName: 'My List',
          alexaLinked: true,
        ),
      ),
    );

    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    expect(find.text('My List'), findsOneWidget);
    expect(find.text('Disconnect Alexa'), findsOneWidget);
  });

  testWidgets('re-opening Settings after the voice list changed shows the new list, not the old one (US5)', (tester) async {
    final GoogleSignInService googleSignInService = GoogleSignInService(
      client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice')),
    );

    // First visit: designated list is "My List" — mirrors having already run US1's designation.
    final AppServices firstVisit = AppServices(
      googleSignInService: googleSignInService,
      householdRepositoryOverride: _FakeHouseholdRepository(
        status: VoiceLinkStatus(
          email: 'alice@example.com',
          name: 'Alice',
          designatedHouseholdId: 'household-1',
          designatedListName: 'My List',
          alexaLinked: true,
        ),
      ),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(key: const ValueKey('visit1'), services: firstVisit)));
    await tester.pumpAndSettle();
    expect(find.text('My List'), findsOneWidget);

    // Second visit (a fresh SettingsPage instance, exactly as happens on real navigation —
    // Navigator.push constructs a new page each time): the user has since re-designated a
    // different list via list_actions_sheet.dart (US5's designateVoiceList call, T024's
    // endpoint unconditionally overwriting DesignatedHouseholdId). Settings must reflect the
    // new list, not a stale cached one — there is no cross-page cache to go stale in the first
    // place, since initState's _load() always re-fetches on construction.
    final AppServices secondVisit = AppServices(
      googleSignInService: googleSignInService,
      householdRepositoryOverride: _FakeHouseholdRepository(
        status: VoiceLinkStatus(
          email: 'alice@example.com',
          name: 'Alice',
          designatedHouseholdId: 'household-2',
          designatedListName: 'Hardware Store',
          alexaLinked: true,
        ),
      ),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(key: const ValueKey('visit2'), services: secondVisit)));
    await tester.pumpAndSettle();

    expect(find.text('Hardware Store'), findsOneWidget);
    expect(find.text('My List'), findsNothing);
  });
}
