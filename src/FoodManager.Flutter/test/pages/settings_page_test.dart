import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/tokens/colors.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/settings_page.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  _FakeGoogleAuthClient({GoogleAccount? initialAccount}) : _current = initialAccount;
  GoogleAccount? _current;
  @override
  GoogleAccount? get currentAccount => _current;
  @override
  Future<GoogleAccount?> signIn() async => _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  Future<void> signOut() async => _current = null;
  @override
  Future<String?> idToken() async => 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

class _FakeHouseholdRepository extends HouseholdRepository {
  _FakeHouseholdRepository({this.status, this.failDisconnect = false, this.refuseBareSignOut = false});
  VoiceLinkStatus? status;
  bool failDisconnect;
  bool refuseBareSignOut;
  bool disconnectCalled = false;
  bool signOutCalled = false;
  bool signOutWithDisconnect = false;
  String? designatedListId;
  int designateCalls = 0;

  @override
  Future<String> designateVoiceList(String googleIdToken, String listId) async {
    designateCalls++;
    designatedListId = listId;
    status = VoiceLinkStatus(email: 'alice@example.com', name: 'Alice', designatedHouseholdId: 'h-$listId',
        designatedListName: 'Chosen', alexaLinked: true, signedIn: true);
    return 'h-$listId';
  }

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async {
    if (status == null) throw HouseholdRequestException(statusCode: 400, body: 'x');
    return status!;
  }

  Completer<void>? gateDisconnect;

  @override
  Future<void> disconnectAlexa(String googleIdToken) async {
    disconnectCalled = true;
    if (gateDisconnect != null) await gateDisconnect!.future;
    if (failDisconnect) throw HouseholdRequestException(statusCode: 503, body: 'down');
    status = VoiceLinkStatus(email: 'alice@example.com', name: 'Alice', designatedHouseholdId: null,
        designatedListName: null, alexaLinked: false, signedIn: true);
  }

  @override
  Future<void> signOut({bool disconnectAlexa = false, String? googleIdToken}) async {
    if (refuseBareSignOut && !disconnectAlexa) {
      throw HouseholdRequestException(statusCode: 409, body: '{"error":"alexa_connected"}');
    }
    signOutCalled = true;
    signOutWithDisconnect = disconnectAlexa;
    status = null;
  }
}

class _RecordingSink implements AnalyticsSink {
  final List<String> events = <String>[];
  bool? collectionEnabled;
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async => events.add(name);
  @override
  Future<void> setCollectionEnabled(bool enabled) async => collectionEnabled = enabled;
}

VoiceLinkStatus _linked({String? listName, String? listId}) => VoiceLinkStatus(
      email: 'alice@example.com', name: 'Alice', designatedHouseholdId: listId,
      designatedListName: listName, alexaLinked: true, signedIn: true,
    );

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  AppServices makeServices({
    VoiceLinkStatus? status,
    GoogleAccount? account,
    _RecordingSink? sink,
    _FakeHouseholdRepository? household,
  }) {
    return AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient(initialAccount: account)),
      householdRepositoryOverride: household ?? _FakeHouseholdRepository(status: status),
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: sink ?? _RecordingSink(), enabled: true),
    );
  }

  testWidgets('not connected shows "Connect to Alexa" and a "Sign in with Google" account row', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: makeServices())));
    await tester.pumpAndSettle();

    expect(find.text('Connect to Alexa'), findsOneWidget);
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.text('Disconnect Alexa'), findsNothing);
  });

  testWidgets('connected shows "Connected · <email>", the voice list with Change, and Disconnect', (tester) async {
    final services = makeServices(
      status: _linked(listName: 'My List', listId: 'h1'),
      account: const GoogleAccount(email: 'alice@example.com', name: 'Alice'),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Disconnect Alexa'), 300.0, scrollable: find.byType(Scrollable).first);

    expect(find.text('Connected'), findsOneWidget);
    expect(find.textContaining('alice@example.com'), findsWidgets);
    expect(find.text('My List'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Disconnect Alexa'), findsOneWidget);
  });

  testWidgets('Change re-points the designation without re-linking (FR-025)', (tester) async {
    final household = _FakeHouseholdRepository(status: _linked(listName: 'My List', listId: 'h1'));
    final services = AppServices(
      googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice'))),
      householdRepositoryOverride: household,
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
    );
    await tester.runAsync(() => services.listRepository.create('Weekly Shop'));

    await pumpWithRealIO(tester, MaterialApp(home: SettingsPage(services: services)));
    await settleRealIO(tester);

    await tester.scrollUntilVisible(find.text('Change'), 300.0, scrollable: find.byType(Scrollable).first);
    await settleRealIO(tester);
    await tester.tap(find.text('Change'));
    await settleRealIO(tester);
    expect(find.text('Choose a list for Alexa'), findsOneWidget);
    await tester.tap(find.text('Weekly Shop').last);
    await settleRealIO(tester);

    expect(household.designateCalls, 1);
  });

  testWidgets('a separate ACCOUNT section shows signed-in state', (tester) async {
    final services = makeServices(
      status: _linked(listName: 'My List', listId: 'h1'),
      account: const GoogleAccount(email: 'alice@example.com', name: 'Alice'),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    expect(find.text('ACCOUNT'), findsOneWidget);
    expect(find.text('Signed in as'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('Disconnect requires confirmation, then clears the link but keeps the user signed in', (tester) async {
    final household = _FakeHouseholdRepository(status: _linked(listName: 'My List', listId: 'h1'));
    final services = AppServices(
      googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice'))),
      householdRepositoryOverride: household,
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Disconnect Alexa'), 300.0, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect Alexa'));
    await tester.pumpAndSettle();
    expect(household.disconnectCalled, isFalse); // confirmation not yet accepted
    await tester.tap(find.widgetWithText(TextButton, 'Disconnect'));
    await tester.pumpAndSettle();

    expect(household.disconnectCalled, isTrue);
    // The ListView is sliver-backed: scrolling down to reach "Disconnect Alexa" above unmounted
    // the (now off-screen) Account card. Scroll back up before asserting on it.
    await tester.scrollUntilVisible(find.text('Signed in as'), -300.0, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Signed in as'), findsOneWidget); // still signed in (FR-029)
  });

  testWidgets('Workstream D: a failed Disconnect releases the busy flag, shows an error with Retry, and stays actionable', (tester) async {
    final household = _FakeHouseholdRepository(status: _linked(listName: 'My List', listId: 'h1'), failDisconnect: true);
    final services = AppServices(
      googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice'))),
      householdRepositoryOverride: household,
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Disconnect Alexa'), 300.0, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect Alexa'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Disconnect'));
    await tester.pumpAndSettle();

    expect(household.disconnectCalled, isTrue);
    expect(find.text('Retry'), findsOneWidget); // SnackBar retry affordance
    // Busy flag released → the row responds again (would hang forever without try/finally).
    await tester.scrollUntilVisible(find.text('Disconnect Alexa'), 300.0, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect Alexa'));
    await tester.pumpAndSettle();
    expect(find.text('Disconnect Alexa?'), findsOneWidget);
  });

  testWidgets('A11Y: a busy Alexa row exposes a null tap handler while an action is in flight', (tester) async {
    final household = _FakeHouseholdRepository(status: _linked(listName: 'My List', listId: 'h1'))
      ..gateDisconnect = Completer<void>();
    final services = AppServices(
      googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice'))),
      householdRepositoryOverride: household,
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Disconnect Alexa'), 300.0, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect Alexa'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Disconnect'));
    await tester.pump(); // action started but gated — _alexaBusy is now true

    final TextButton row = tester.widget(find.widgetWithText(TextButton, 'Disconnect Alexa'));
    expect(row.onPressed, isNull);

    household.gateDisconnect!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('H: connected-account email + confirm-dialog body use a legible design-system token (WCAG 1.4.3)',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: SettingsPage(
      services: makeServices(status: _linked(listName: 'My List', listId: 'h1')),
    )));
    await tester.pumpAndSettle();

    const FmColorScheme colors = FmColorScheme.light();
    final Text emailRow = tester.widget(find.text('alice@example.com').first);
    expect(emailRow.style!.color, colors.onSurface);

    await tester.scrollUntilVisible(find.text('Disconnect Alexa'), 300.0, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect Alexa'));
    await tester.pumpAndSettle();
    final Text dialogBody = tester.widget(find.textContaining('This fully unlinks your Alexa account'));
    expect(dialogBody.style!.color, colors.onSurfaceVariant);
  });

  testWidgets('a bare Sign out while connected is refused and offers "Disconnect Alexa & sign out"', (tester) async {
    final household = _FakeHouseholdRepository(status: _linked(listName: 'My List', listId: 'h1'));
    final services = AppServices(
      googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice'))),
      householdRepositoryOverride: household,
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    expect(find.text('Disconnect Alexa & sign out?'), findsOneWidget);
    expect(household.signOutCalled, isFalse);

    await tester.tap(find.widgetWithText(TextButton, 'Disconnect Alexa & sign out'));
    await tester.pumpAndSettle();

    expect(household.signOutCalled, isTrue);
    expect(household.signOutWithDisconnect, isTrue);
  });

  testWidgets('a bare Sign out while NOT connected just signs out', (tester) async {
    final household = _FakeHouseholdRepository(
      status: VoiceLinkStatus(email: 'alice@example.com', name: 'Alice', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: false, signedIn: true),
    );
    final services = AppServices(
      googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice'))),
      householdRepositoryOverride: household,
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    expect(household.signOutCalled, isTrue);
    expect(household.signOutWithDisconnect, isFalse);
  });

  testWidgets('F3: after Disconnect Alexa & sign out, the page shows signed-out (not still "Connected")', (tester) async {
    final household = _FakeHouseholdRepository(status: _linked(listName: 'My List', listId: 'h1'));
    final services = AppServices(
      googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice'))),
      householdRepositoryOverride: household,
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Disconnect Alexa & sign out'));
    await tester.pumpAndSettle();
    // The sign-out handler is a fire-and-forget onTap with several await hops; pump once more so
    // the post-markSignedOut rebuild is applied before asserting.
    await tester.pump();
    await tester.pumpAndSettle();

    // Scroll the (now shorter) list back to the top so the ACCOUNT / ALEXA sections rebuild
    // (this sliver-backed ListView only builds children that intersect the viewport).
    await tester.scrollUntilVisible(find.text('Sign in with Google'), -300.0,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();

    expect(find.text('Connected'), findsNothing);
    expect(find.text('Sign in with Google'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Connect to Alexa'), 300.0,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Connect to Alexa'), findsOneWidget);
  });

  testWidgets('F6: a bare Sign out refused with 409 routes to the combined Disconnect Alexa & sign out', (tester) async {
    final household = _FakeHouseholdRepository(
      status: VoiceLinkStatus(email: 'alice@example.com', name: 'Alice', designatedHouseholdId: null,
          designatedListName: null, alexaLinked: false, signedIn: true),
      refuseBareSignOut: true,
    );
    final services = AppServices(
      googleSignInService: GoogleSignInService(
          client: _FakeGoogleAuthClient(initialAccount: const GoogleAccount(email: 'alice@example.com', name: 'Alice'))),
      householdRepositoryOverride: household,
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    expect(find.text('Disconnect Alexa & sign out?'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Disconnect Alexa & sign out'));
    await tester.pumpAndSettle();

    expect(household.signOutCalled, isTrue);
    expect(household.signOutWithDisconnect, isTrue);
  });

  testWidgets('Privacy section: "Share anonymous usage data" toggle defaults on; turning it off persists', (tester) async {
    final sink = _RecordingSink();
    final settings = SettingsService();
    final services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      analyticsService: AnalyticsService(settingsService: settings, sink: sink, enabled: true),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    // The Privacy card sits below the fold on the default test viewport — scroll it into view
    // (this sliver-backed ListView only builds children that intersect the viewport).
    await tester.scrollUntilVisible(find.text('Share anonymous usage data'), 300.0,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Share anonymous usage data'), findsOneWidget);
    await tester.ensureVisible(find.byType(Switch));
    await tester.pumpAndSettle();
    final Switch toggle = tester.widget(find.byType(Switch));
    expect(toggle.value, isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(sink.collectionEnabled, isFalse);
    expect(services.analyticsService.enabled, isFalse);
    expect(await settings.getAnalyticsEnabled(), isFalse);
  });

  testWidgets('A3: tapping the privacy label (not just the switch) toggles it', (tester) async {
    final sink = _RecordingSink();
    final settings = SettingsService();
    final services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      analyticsService: AnalyticsService(settingsService: settings, sink: sink, enabled: true),
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Share anonymous usage data'), 300.0,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsOneWidget);
    await tester.ensureVisible(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    // Tap the row on the label, well away from the trailing Switch — the label must be part of
    // the target (A3).
    await tester.tapAt(tester.getCenter(find.text('Share anonymous usage data')));
    await tester.pumpAndSettle();

    expect(await settings.getAnalyticsEnabled(), isFalse);
  });
}
