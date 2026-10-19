import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/pages/alexa_troubleshooting_page.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/alexa_diagnosis.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_support.dart';

/// Spec 031: the help page shows one diagnosis card for the reason the last check failed, instead
/// of a list of generic tips.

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
  _FakeHousehold({this.pollResult, this.onPoll}) : super();
  final LinkStatusResult? pollResult;

  /// Replaces [pollResult] when set (to throw, or to wait on a completer).
  final Future<LinkStatusResult> Function()? onPoll;
  int polls = 0;

  @override
  Future<HouseholdInfo> read() async => HouseholdInfo(deviceId: 'device-1');
  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async => VoiceLinkStatus(
      email: 'a@b.c', name: 'A', designatedHouseholdId: null, designatedListName: null, alexaLinked: false);
  @override
  Future<LinkStatusResult> linkStatus({
    required String googleIdToken,
    String? originatingListId,
    String? originatingListName,
  }) async {
    polls++;
    if (onPoll != null) return onPoll!();
    return pollResult ?? LinkStatusResult(status: 'not_linked');
  }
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

AlexaConnectionService _service(_FakeHousehold household) => AlexaConnectionService(
      householdRepository: household,
      sessionTokenStore: SessionTokenStore(store: _MapSecure()),
      analytics: AnalyticsService(settingsService: SettingsService(), sink: _NullSink(), enabled: false),
      googleSignInService: GoogleSignInService(client: _FakeGoogle()),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> pumpPage(
    WidgetTester tester,
    AlexaConnectionService? service, {
    AuthService? authService,
    ValueListenable<bool>? isOffline,
  }) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: AlexaTroubleshootingPage(connectionService: service, authService: authService, isOffline: isOffline),
    ));
    await tester.pumpAndSettle();
  }

  AuthService authService() => AuthService(
        api: AuthApi(baseUrl: 'http://127.0.0.1:1'),
        sessionTokenStore: SessionTokenStore(store: _MapSecure()),
        accountStore: InMemorySignedInAccountStore(),
        deviceId: () async => 'device-1',
      );

  /// A service whose connect check has already failed against [household].
  Future<AlexaConnectionService> failedService(_FakeHousehold household) async {
    final AlexaConnectionService svc = _service(household)..beginConnect(entryPoint: ConnectEntryPoint.settings);
    await svc.confirmLink();
    return svc;
  }

  Finder cardOf(AlexaDiagnosisKind k) => find.byKey(Key('diagnosis-card-${k.name}'));
  final Finder anyCard = find.byWidgetPredicate(
      (Widget w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('diagnosis-card-'));

  group('one diagnosis card per failure reason', () {
    testWidgets('not linked: enable the skill, same sign-in method, check again', (tester) async {
      final AlexaConnectionService svc = await failedService(_FakeHousehold());
      expect(svc.flow.value.failureReason, ConnectFailureReason.notLinked);

      await pumpPage(tester, svc);

      expect(anyCard, findsOneWidget);
      expect(cardOf(AlexaDiagnosisKind.notLinked), findsOneWidget);
      expect(find.text("Alexa isn't linked yet"), findsOneWidget);
      expect(find.textContaining('Tap Enable to Use.'), findsOneWidget);
      expect(find.byKey(const Key('troubleshooting-try-again')), findsOneWidget);
    });

    testWidgets('disconnected here: disable and re-enable, naming the sign-in method used here', (tester) async {
      final AlexaConnectionService svc = await failedService(
          _FakeHousehold(pollResult: LinkStatusResult(status: 'not_linked', alexaPreviouslyLinked: true)));
      expect(svc.flow.value.failureReason, ConnectFailureReason.relinkInAlexa);
      final _MapSecure secure = _MapSecure()..v['alexa_session_token'] = 'tok';
      final InMemorySignedInAccountStore cache = InMemorySignedInAccountStore();
      await cache.write(const SignedInAccount(
          email: 'a@b.c', methods: <SignInMethodInfo>[SignInMethodInfo(provider: 'amazon', id: 'm1')]));
      final AuthService auth = AuthService(
        api: AuthApi(baseUrl: 'http://127.0.0.1:1'),
        sessionTokenStore: SessionTokenStore(store: secure),
        accountStore: cache,
        deviceId: () async => 'device-1',
      );
      await tester.runAsync(auth.hydrate);

      await pumpPage(tester, svc, authService: auth);

      expect(anyCard, findsOneWidget);
      expect(cardOf(AlexaDiagnosisKind.relinkInAlexa), findsOneWidget);
      expect(find.text("Alexa still thinks it's connected"), findsOneWidget);
      expect(find.textContaining('Disable Skill, then Enable to Use'), findsOneWidget);
      expect(find.textContaining('Sign in with Amazon.'), findsOneWidget);
      expect(find.byKey(const Key('troubleshooting-add-sign-in-method')), findsNothing);
    });

    testWidgets('relink card falls back to a general phrase when the methods are not known', (tester) async {
      final AlexaConnectionService svc = await failedService(
          _FakeHousehold(pollResult: LinkStatusResult(status: 'not_linked', alexaPreviouslyLinked: true)));

      await pumpPage(tester, svc);

      expect(find.textContaining('the method you use in Food Manager'), findsOneWidget);
    });

    testWidgets('server fault: says it is on our side and has no Alexa steps', (tester) async {
      final AlexaConnectionService svc =
          await failedService(_FakeHousehold(pollResult: LinkStatusResult(status: 'error', httpStatus: 500)));
      expect(svc.flow.value.failureReason, ConnectFailureReason.server);

      await pumpPage(tester, svc);

      expect(anyCard, findsOneWidget);
      expect(cardOf(AlexaDiagnosisKind.server), findsOneWidget);
      expect(find.textContaining('not caused by anything you did'), findsOneWidget);
      expect(find.textContaining('Enable to Use'), findsNothing);
    });

    testWidgets('sign-in refused by the server: sign-in card', (tester) async {
      final AlexaConnectionService svc =
          await failedService(_FakeHousehold(pollResult: LinkStatusResult(status: 'error', httpStatus: 401)));
      expect(svc.flow.value.failureReason, ConnectFailureReason.signInFailed);

      await pumpPage(tester, svc);

      expect(anyCard, findsOneWidget);
      expect(cardOf(AlexaDiagnosisKind.signInFailed), findsOneWidget);
    });

    testWidgets('no connection when checking: no-connection card', (tester) async {
      final AlexaConnectionService svc =
          await failedService(_FakeHousehold(onPoll: () async => throw const SocketException('down')));
      expect(svc.flow.value.failureReason, ConnectFailureReason.network);

      await pumpPage(tester, svc);

      expect(anyCard, findsOneWidget);
      expect(cardOf(AlexaDiagnosisKind.network), findsOneWidget);
      expect(find.textContaining('Enable to Use'), findsNothing);
    });

    testWidgets('while the device is offline the no-connection card replaces the card, and back again', (tester) async {
      final AlexaConnectionService svc = await failedService(
          _FakeHousehold(pollResult: LinkStatusResult(status: 'not_linked', alexaPreviouslyLinked: true)));
      final ValueNotifier<bool> offline = ValueNotifier<bool>(true);
      addTearDown(offline.dispose);

      await pumpPage(tester, svc, isOffline: offline);
      expect(cardOf(AlexaDiagnosisKind.network), findsOneWidget);
      expect(cardOf(AlexaDiagnosisKind.relinkInAlexa), findsNothing);

      offline.value = false;
      await tester.pumpAndSettle();
      expect(cardOf(AlexaDiagnosisKind.relinkInAlexa), findsOneWidget);
      expect(anyCard, findsOneWidget);
    });

    testWidgets('the card is a live region so a change is announced', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      final AlexaConnectionService svc = await failedService(_FakeHousehold());
      await pumpPage(tester, svc);

      final SemanticsNode node = tester.getSemantics(find.text("Alexa isn't linked yet"));
      expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      handle.dispose();
    });
  });

  group('actions', () {
    testWidgets('Check again re-runs the check and keeps the card, even while it runs', (tester) async {
      final Completer<LinkStatusResult> gate = Completer<LinkStatusResult>();
      bool first = true;
      final _FakeHousehold household = _FakeHousehold(onPoll: () {
        if (first) {
          first = false;
          return Future<LinkStatusResult>.value(LinkStatusResult(status: 'not_linked'));
        }
        return gate.future;
      });
      final AlexaConnectionService svc = await failedService(household);
      await pumpPage(tester, svc);
      expect(household.polls, 1);

      await tester.tap(find.byKey(const Key('troubleshooting-try-again')));
      await tester.pump();

      expect(household.polls, 2);
      expect(svc.flow.value.state, ConnectFlowState.confirming);
      // The card does not flip to the general one mid-check, and the button cannot be tapped twice.
      expect(cardOf(AlexaDiagnosisKind.notLinked), findsOneWidget);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('troubleshooting-try-again'))).onPressed, isNull);

      gate.complete(LinkStatusResult(status: 'not_linked'));
      await tester.pumpAndSettle();
      expect(cardOf(AlexaDiagnosisKind.notLinked), findsOneWidget);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('troubleshooting-try-again'))).onPressed, isNotNull);
    });

    testWidgets('the not-linked card offers "Add a sign-in method", which opens the add flow', (tester) async {
      final AlexaConnectionService svc = await failedService(_FakeHousehold());
      await pumpPage(tester, svc, authService: authService());

      expect(find.byKey(const Key('troubleshooting-add-sign-in-method')), findsOneWidget);
      await tester.tap(find.byKey(const Key('troubleshooting-add-sign-in-method')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sign-in-email')), findsOneWidget);
      expect(find.text('Add a sign-in method'), findsWidgets);
    });

    testWidgets('without a sign-in service there is no add button', (tester) async {
      final AlexaConnectionService svc = await failedService(_FakeHousehold());
      await pumpPage(tester, svc);
      expect(find.byKey(const Key('troubleshooting-add-sign-in-method')), findsNothing);
    });
  });

  group('without a failed check', () {
    testWidgets('the standalone help page shows "How connecting works" and no actions', (tester) async {
      await pumpPage(tester, null, authService: authService());

      expect(cardOf(AlexaDiagnosisKind.howItWorks), findsOneWidget);
      expect(anyCard, findsOneWidget);
      expect(find.text('How connecting works'), findsOneWidget);
      expect(find.byKey(const Key('troubleshooting-try-again')), findsNothing);
      expect(find.byKey(const Key('troubleshooting-add-sign-in-method')), findsNothing);
    });

    testWidgets('a journey that has not failed yet shows the same general card', (tester) async {
      final AlexaConnectionService svc = _service(_FakeHousehold())..beginConnect(entryPoint: ConnectEntryPoint.settings);
      await pumpPage(tester, svc);

      expect(cardOf(AlexaDiagnosisKind.howItWorks), findsOneWidget);
      expect(find.byKey(const Key('troubleshooting-try-again')), findsNothing);
    });

    testWidgets('the old tips are not shown expanded', (tester) async {
      final AlexaConnectionService svc = await failedService(_FakeHousehold());
      await pumpPage(tester, svc);

      expect(find.text('Check your region'), findsNothing);
      expect(find.text('Check the skill name'), findsNothing);
    });
  });

  testWidgets('the page meets the accessibility guidelines with a card shown', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final AlexaConnectionService svc = await failedService(_FakeHousehold());

    await pumpPage(tester, svc, authService: authService());

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
