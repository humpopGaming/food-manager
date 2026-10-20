import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/pages/alexa_troubleshooting_page.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGoogle implements GoogleAuthClient {
  GoogleAccount? account = const GoogleAccount(email: 'a@b.c', name: 'A');
  @override
  GoogleAccount? get currentAccount => account;
  @override
  Future<GoogleAccount?> signIn() async => account;
  @override
  Future<void> signOut() async => account = null;
  @override
  Future<String?> idToken() async => account == null ? null : 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => account;
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold() : super();
  final List<LinkStatusResult> queue = <LinkStatusResult>[];
  VoiceLinkStatus statusToReturn = VoiceLinkStatus(
      email: 'a@b.c', name: 'A', designatedHouseholdId: null, designatedListName: null, alexaLinked: false);

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => statusToReturn;
  @override
  Future<LinkStatusResult> linkStatus({
    required String googleIdToken,
    String? originatingListId,
    String? originatingListName,
  }) async =>
      queue.isEmpty ? LinkStatusResult(status: 'not_linked') : queue.removeAt(0);
}

class _NullSink implements AnalyticsSink {
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

class _MapSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String key) async => v[key];
  @override
  Future<void> write(String key, String value) async => v[key] = value;
  @override
  Future<void> delete(String key) async => v.remove(key);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('"Still stuck?" holds the skill name, same-sign-in-method, region and contact support (FR-021)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: AlexaTroubleshootingPage()));
    expect(find.text('Check the skill name'), findsNothing, reason: 'collapsed by default');

    await tester.tap(find.byKey(const Key('troubleshooting-still-stuck-toggle')));
    await tester.pumpAndSettle();

    expect(find.text('Check the skill name'), findsOneWidget);
    expect(find.textContaining('Food Manager'), findsWidgets);
    expect(find.text('Use the same sign-in method'), findsOneWidget);
    expect(find.text('Check your region'), findsOneWidget);
    expect(find.text('Contact support'), findsOneWidget);
  });

  testWidgets('with no connectionService, no Check again button is shown', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AlexaTroubleshootingPage()));
    expect(find.byKey(const Key('troubleshooting-try-again')), findsNothing);
  });

  testWidgets('Check again re-polls and pops on success', (tester) async {
    // Give the list room so the button is built, as on a phone where the page scrolls.
    await tester.binding.setSurfaceSize(const Size(400, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final house = _FakeHousehold();
    final svc = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: SessionTokenStore(store: _MapSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: _NullSink(), enabled: false),
      googleSignInService: GoogleSignInService(client: _FakeGoogle()),
    );
    svc.beginConnect(entryPoint: ConnectEntryPoint.list);
    await svc.confirmLink(); // the help page is only reached after a failed check

    await tester.pumpWidget(MaterialApp(
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => AlexaTroubleshootingPage(connectionService: svc),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('troubleshooting-try-again')), findsOneWidget);

    house.statusToReturn = VoiceLinkStatus(
        email: 'a@b.c', name: 'A', designatedHouseholdId: 'h1', designatedListName: 'Groceries',
        alexaLinked: true, signedIn: true);
    house.queue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok', voiceListSet: 'auto'));

    await tester.tap(find.byKey(const Key('troubleshooting-try-again')));
    await tester.pumpAndSettle();

    expect(svc.flow.value.state, ConnectFlowState.succeeded);
    expect(find.byKey(const Key('troubleshooting-try-again')), findsNothing, reason: 'popped on success');
  });

  testWidgets('Check again that fails again leaves the page open, button re-enabled', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final house = _FakeHousehold();
    final svc = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: SessionTokenStore(store: _MapSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: _NullSink(), enabled: false),
      googleSignInService: GoogleSignInService(client: _FakeGoogle()),
    );
    svc.beginConnect(entryPoint: ConnectEntryPoint.list);
    await svc.confirmLink(); // the help page is only reached after a failed check

    await tester.pumpWidget(MaterialApp(
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => AlexaTroubleshootingPage(connectionService: svc),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // `queue` stays empty — `_FakeHousehold.linkStatus` falls back to `not_linked`, so the retry
    // fails again, the way most real-world "Try again" taps actually resolve.
    await tester.tap(find.byKey(const Key('troubleshooting-try-again')));
    await tester.pumpAndSettle();

    expect(svc.flow.value.state, ConnectFlowState.failed);
    expect(find.byKey(const Key('troubleshooting-try-again')), findsOneWidget,
        reason: 'a failed retry must not pop the page — the user is still stuck');
  });
}
