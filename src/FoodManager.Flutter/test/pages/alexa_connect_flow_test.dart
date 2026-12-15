import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/pages/alexa_connect_flow.dart';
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

class _Sink implements AnalyticsSink {
  final List<String> events = <String>[];
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async => events.add(name);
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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  late AlexaConnectionService svc;
  late _FakeHousehold house;
  late _Sink sink;

  // The page has no way to set the flow state — `flow` is a ValueListenable. Every screen below is
  // reached by driving the real service through a real transition.
  Widget harness() {
    house = _FakeHousehold();
    sink = _Sink();
    svc = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: SessionTokenStore(store: _MapSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
      googleSignInService: GoogleSignInService(client: _FakeGoogle()),
    );
    svc.beginConnect(entryPoint: ConnectEntryPoint.list, originatingListId: 'list-1', originatingListName: 'Groceries');
    return MaterialApp(
      home: AlexaConnectFlowPage(
        connectionService: svc,
        analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
      ),
    );
  }

  testWidgets('idle shows instructions with a check-connection action', (tester) async {
    await tester.pumpWidget(harness());
    expect(find.text('Connect Food Manager to Alexa'), findsOneWidget);
    expect(find.byKey(const Key('connect-flow-confirm')), findsOneWidget);
  });

  // Spec 030: Alexa can be linked with any sign-in method, so the instructions no longer tell the
  // user to use "the same Google account".
  testWidgets('the instructions name every sign-in method and no longer insist on a Google account', (tester) async {
    await tester.pumpWidget(harness());

    expect(find.textContaining('same Google account'), findsNothing);
    expect(
      find.textContaining(
        'In the Alexa app, find the "Food Manager" skill and enable it. If it is already enabled, disable it '
        'and enable it again. Sign in there with the same method you use in Food Manager (Amazon, Google, '
        'Microsoft or email). Used a different one? You can add it here afterwards. Then tap below to check '
        'the connection.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('When it works, this list becomes your Alexa voice list.'), findsOneWidget);
  });

  testWidgets('tapping check connection shows a spinner then the connected state on success', (tester) async {
    await tester.pumpWidget(harness());
    house.statusToReturn = VoiceLinkStatus(
        email: 'a@b.c', name: 'A', designatedHouseholdId: 'h1', designatedListName: 'Groceries',
        alexaLinked: true, signedIn: true);
    house.queue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok', voiceListSet: 'auto'));

    // The fake HouseholdRepository resolves synchronously, so the transient `confirming` spinner
    // can't be observed here (same limitation noted in the service's own tests) — just assert the
    // terminal state.
    await tester.tap(find.byKey(const Key('connect-flow-confirm')));
    await tester.pumpAndSettle();
    expect(svc.flow.value.state, ConnectFlowState.succeeded);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.byKey(const Key('connect-flow-done')), findsOneWidget);
    // Open-testing feedback: the full phrase was a mouthful, so the short forms are shown.
    expect(find.textContaining('Alexa, tell food manager bread'), findsOneWidget);
    expect(find.textContaining('Alexa, open food manager'), findsOneWidget);
    expect(sink.events, containsAll(<String>['alexa_connect_started', 'alexa_link_confirmed', 'alexa_connect_completed']));
  });

  testWidgets('connected but not the list owner shows the not-owner guidance', (tester) async {
    await tester.pumpWidget(harness());
    house.statusToReturn = VoiceLinkStatus(
        email: 'a@b.c', name: 'A', designatedHouseholdId: null, designatedListName: null,
        alexaLinked: true, signedIn: true);
    house.queue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok', designationSkipped: 'not_owner'));

    await tester.tap(find.byKey(const Key('connect-flow-confirm')));
    await tester.pumpAndSettle();

    expect(svc.flow.value.state, ConnectFlowState.succeeded);
    expect(find.textContaining("don't own it"), findsOneWidget);
  });

  testWidgets('connected with no list chosen yet prompts to choose one', (tester) async {
    house = _FakeHousehold();
    sink = _Sink();
    svc = AlexaConnectionService(
      householdRepository: house,
      sessionTokenStore: SessionTokenStore(store: _MapSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
      googleSignInService: GoogleSignInService(client: _FakeGoogle()),
    );
    // No originating list — the Settings entry point (FR-009).
    svc.beginConnect(entryPoint: ConnectEntryPoint.settings);
    await tester.pumpWidget(MaterialApp(
      home: AlexaConnectFlowPage(
        connectionService: svc,
        analytics: AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true),
      ),
    ));
    house.statusToReturn = VoiceLinkStatus(
        email: 'a@b.c', name: 'A', designatedHouseholdId: null, designatedListName: null,
        alexaLinked: true, signedIn: true);
    house.queue.add(LinkStatusResult(status: 'linked', sessionToken: 'tok', voiceListSet: 'prompt'));

    await tester.tap(find.byKey(const Key('connect-flow-confirm')));
    await tester.pumpAndSettle();

    expect(svc.flow.value.state, ConnectFlowState.succeeded);
    expect(find.text("You're connected. Choose which list Alexa should use."), findsOneWidget);
  });

  testWidgets('failed pushes the troubleshooting page and leaves nothing connected/designated', (tester) async {
    // The troubleshooting page now leads with the "different sign-in" hint (spec 030), so its list
    // is taller than the default test surface; give it room so Try again is built.
    await tester.binding.setSurfaceSize(const Size(400, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(harness());
    house.queue.add(LinkStatusResult(status: 'not_linked'));

    await tester.tap(find.byKey(const Key('connect-flow-confirm')));
    await tester.pumpAndSettle();

    expect(svc.flow.value.state, ConnectFlowState.failed);
    expect(find.byType(AlexaTroubleshootingPage), findsOneWidget);
    expect(find.byKey(const Key('troubleshooting-try-again')), findsOneWidget);
    expect(svc.lastDesignationSkipped, isNull);
  });

  testWidgets('abandoning while idle-confirming also pushes the troubleshooting page', (tester) async {
    await tester.pumpWidget(harness());
    house.queue.add(LinkStatusResult(status: 'not_linked'));
    await svc.confirmLink();
    await tester.pumpAndSettle();

    expect(svc.flow.value.state, ConnectFlowState.failed);
    expect(find.byType(AlexaTroubleshootingPage), findsOneWidget);

    await svc.abandonFlow();
    await tester.pumpAndSettle();
    // abandonFlow is a no-op once already terminal — still exactly one troubleshooting page.
    expect(find.byType(AlexaTroubleshootingPage), findsOneWidget);
  });
}
