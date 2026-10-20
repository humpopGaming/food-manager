import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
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

  group('detects a relink by itself (US2)', () {
    /// Opens the page on top of a host route (so a pop is visible) with [svc], already failed.
    Future<void> openHosted(WidgetTester tester, AlexaConnectionService svc, {ValueListenable<bool>? offline}) async {
      await tester.binding.setSurfaceSize(const Size(400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: FmAppTheme.light(),
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(
                builder: (_) => AlexaTroubleshootingPage(connectionService: svc, isOffline: offline),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    LinkStatusResult linked() => LinkStatusResult(
        status: 'linked',
        sessionToken: 'tok',
        voiceLinkStatus: VoiceLinkStatus(
            email: 'a@b.c', name: 'A', designatedHouseholdId: null, designatedListName: null, alexaLinked: true));

    testWidgets('re-checks every 5 seconds while the page is open', (tester) async {
      final _FakeHousehold household = _FakeHousehold();
      final AlexaConnectionService svc = await failedService(household);
      await openHosted(tester, svc);
      final int before = household.polls;

      await tester.pump(const Duration(seconds: 5));
      expect(household.polls, before + 1);
      await tester.pump(const Duration(seconds: 5));
      expect(household.polls, before + 2);
    });

    testWidgets('returning to the app checks straight away', (tester) async {
      final _FakeHousehold household = _FakeHousehold();
      final AlexaConnectionService svc = await failedService(household);
      await openHosted(tester, svc);
      final int before = household.polls;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(household.polls, before + 1);
    });

    testWidgets('when the link appears the page closes by itself and says Connected', (tester) async {
      final List<String> announced = <String>[];
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (dynamic m) async {
        if (m is Map && m['type'] == 'announce') announced.add((m['data'] as Map)['message'] as String);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, null));
      bool found = false;
      final _FakeHousehold household = _FakeHousehold(
          onPoll: () async => found ? linked() : LinkStatusResult(status: 'not_linked', alexaPreviouslyLinked: true));
      final AlexaConnectionService svc = await failedService(household);
      await openHosted(tester, svc);
      expect(find.byType(AlexaTroubleshootingPage), findsOneWidget);

      found = true; // the user finished in the Alexa app
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(svc.flow.value.state, ConnectFlowState.succeeded);
      expect(find.byType(AlexaTroubleshootingPage), findsNothing);
      expect(announced, contains('Connected'));
    });

    testWidgets('unsuccessful and failing checks show nothing new: no spinner, snackbar or dialog, same card',
        (tester) async {
      int call = 0;
      // The user's own check says not linked; the background checks then alternate between a slow
      // connection (throws) and "still not linked".
      final _FakeHousehold household = _FakeHousehold(onPoll: () async {
        call++;
        if (call > 1 && call.isEven) throw const SocketException('slow');
        return LinkStatusResult(status: 'not_linked');
      });
      final AlexaConnectionService svc = await failedService(household);
      expect(svc.flow.value.failureReason, ConnectFailureReason.notLinked);
      await openHosted(tester, svc);

      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 5));
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(cardOf(AlexaDiagnosisKind.notLinked), findsOneWidget);
        expect(find.byType(AlexaTroubleshootingPage), findsOneWidget);
      }
      expect(household.polls, 5, reason: 'the visible check plus four background ones');
    });

    testWidgets('closing the page stops the checks', (tester) async {
      final _FakeHousehold household = _FakeHousehold();
      final AlexaConnectionService svc = await failedService(household);
      await openHosted(tester, svc);

      Navigator.of(tester.element(find.byType(AlexaTroubleshootingPage))).pop();
      await tester.pumpAndSettle();
      final int before = household.polls;
      await tester.pump(const Duration(seconds: 30));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 30));

      expect(household.polls, before);
    });

    testWidgets('no checks while offline, and they pick up when the connection returns', (tester) async {
      final _FakeHousehold household = _FakeHousehold();
      final AlexaConnectionService svc = await failedService(household);
      final ValueNotifier<bool> offline = ValueNotifier<bool>(true);
      addTearDown(offline.dispose);
      await openHosted(tester, svc, offline: offline);
      final int before = household.polls;

      await tester.pump(const Duration(seconds: 30));
      expect(household.polls, before);

      offline.value = false;
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(household.polls, before + 1);
    });

    testWidgets('never started for the standalone help page or a journey that has not failed', (tester) async {
      final _FakeHousehold household = _FakeHousehold();
      final AlexaConnectionService idle = _service(household)..beginConnect(entryPoint: ConnectEntryPoint.settings);

      await pumpPage(tester, idle);
      await tester.pump(const Duration(seconds: 30));
      expect(household.polls, 0);

      await pumpPage(tester, null);
      await tester.pump(const Duration(seconds: 30));
      expect(household.polls, 0);
    });
  });

  group('"Still stuck?" and the diagnostics code (US3)', () {
    const String fixedCode = 'FM-NL-0.1.023-9-2610191530';
    final List<String> requested = <String>[];
    Future<String> codeFor(String letter) async {
      requested.add(letter);
      return 'FM-$letter-0.1.023-9-2610191530';
    }

    /// Mocks the clipboard; [fail] makes setData throw as a locked-down device would.
    List<String> mockClipboard(WidgetTester tester, {bool fail = false}) {
      final List<String> copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          if (fail) throw PlatformException(code: 'unavailable');
          copied.add((call.arguments as Map<dynamic, dynamic>)['text'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      return copied;
    }

    Future<void> pumpStuck(WidgetTester tester, AlexaConnectionService? svc) async {
      await tester.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: FmAppTheme.light(),
        home: AlexaTroubleshootingPage(connectionService: svc, diagnosticsCode: codeFor),
      ));
      await tester.pumpAndSettle();
    }

    setUp(requested.clear);

    testWidgets('collapsed first; expanding shows the old tips and the code for the card on screen', (tester) async {
      final AlexaConnectionService svc = await failedService(_FakeHousehold());
      await pumpStuck(tester, svc);
      expect(find.text('Check the skill name'), findsNothing);
      expect(find.byKey(const Key('troubleshooting-copy-code')), findsNothing);

      await tester.tap(find.byKey(const Key('troubleshooting-still-stuck-toggle')));
      await tester.pumpAndSettle();

      for (final String tip in <String>['Check the skill name', 'Skill already enabled?', 'Use the same sign-in method', 'Check your region', 'Contact support']) {
        expect(find.text(tip), findsOneWidget);
      }
      expect(find.text(fixedCode), findsOneWidget);
      expect(requested.last, 'NL');
    });

    testWidgets('Copy code puts the code on the clipboard and confirms', (tester) async {
      final List<String> copied = mockClipboard(tester);
      final AlexaConnectionService svc = await failedService(_FakeHousehold());
      await pumpStuck(tester, svc);
      await tester.tap(find.byKey(const Key('troubleshooting-still-stuck-toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('troubleshooting-copy-code')));
      await tester.pumpAndSettle();

      expect(copied, <String>[fixedCode]);
      expect(find.text('Code copied'), findsOneWidget);
    });

    testWidgets('a clipboard that refuses leaves the code on screen and says it could not copy', (tester) async {
      mockClipboard(tester, fail: true);
      final AlexaConnectionService svc = await failedService(_FakeHousehold());
      await pumpStuck(tester, svc);
      await tester.tap(find.byKey(const Key('troubleshooting-still-stuck-toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('troubleshooting-copy-code')));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't copy"), findsOneWidget);
      expect(find.text('Code copied'), findsNothing);
      expect(find.text(fixedCode), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the standalone help page offers the general code', (tester) async {
      await pumpStuck(tester, null);
      await tester.tap(find.byKey(const Key('troubleshooting-still-stuck-toggle')));
      await tester.pumpAndSettle();

      expect(requested.last, 'GN');
      expect(find.byKey(const Key('troubleshooting-copy-code')), findsOneWidget);
    });

    testWidgets('the section is reachable by screen reader and its controls are large enough', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      final AlexaConnectionService svc = await failedService(_FakeHousehold());
      await pumpStuck(tester, svc);
      await tester.tap(find.byKey(const Key('troubleshooting-still-stuck-toggle')));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel(RegExp('Still stuck')), findsWidgets);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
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
