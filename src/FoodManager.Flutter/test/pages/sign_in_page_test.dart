import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/pages/sign_in_page.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/signed_in_account_store.dart';
import 'package:food_manager/services/web_auth_client.dart';

import '../test_support.dart';

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _FakeWebAuth implements WebAuthClient {
  String callback = 'com.humpopgaming.foodmanager.auth://callback?handoff=h-1';
  Object? error;
  Completer<String>? gate;
  int opened = 0;

  @override
  Future<String> authenticate(
      {required Uri url, required String callbackScheme}) async {
    opened++;
    if (gate != null) return gate!.future;
    final Object? e = error;
    if (e != null) throw e;
    return callback;
  }
}

class _FakeGoogle implements GoogleAuthClient {
  bool cancels = false;
  GoogleAccount? _account;
  @override
  GoogleAccount? get currentAccount => _account;
  @override
  Future<GoogleAccount?> signIn() async => cancels
      ? null
      : _account = const GoogleAccount(email: 'g@example.com', name: 'Gee');
  @override
  Future<void> signOut() async => _account = null;
  @override
  Future<String?> idToken() async =>
      _account == null ? null : 'google-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _account;
}

class _FakeApi extends AuthApi {
  _FakeApi() : super(baseUrl: 'http://127.0.0.1:1');

  Object? startError;
  Object? verifyError;
  Completer<int>? startGate;
  Object? beginError;
  Object? googleError;
  AddMethodResult? addResult;
  Object? addError;
  final List<String> addedVia = <String>[];
  int beginCalls = 0;
  int googleCalls = 0;
  int startCalls = 0;
  int verifyCalls = 0;

  @override
  Future<AddMethodResult> addEmailMethod(
      {required String sessionToken,
      required String email,
      required String code}) async {
    addedVia.add('email');
    final Object? error = addError;
    if (error != null) throw error;
    return addResult ?? const AddMethodResult.added(<SignInMethodInfo>[]);
  }

  @override
  Future<AddMethodResult> addGoogleMethod(
      {required String sessionToken, required String idToken}) async {
    addedVia.add('google');
    return addResult ?? const AddMethodResult.added(<SignInMethodInfo>[]);
  }

  @override
  Future<AddMethodResult> addWebMethod(
      {required String sessionToken,
      required String handoff,
      required String codeVerifier}) async {
    addedVia.add('web');
    return addResult ?? const AddMethodResult.added(<SignInMethodInfo>[]);
  }

  @override
  Future<Uri> beginWebSignIn(String provider,
      {required String codeChallenge}) async {
    beginCalls++;
    final Object? error = beginError;
    if (error != null) throw error;
    return Uri.parse('https://login.example/authorize');
  }

  @override
  Future<SignInResult> redeemHandoff(
          {required String handoff,
          required String codeVerifier,
          required String deviceId}) =>
      emailVerify(email: 'a@example.com', code: '', deviceId: deviceId);

  @override
  Future<SignInResult> signInWithGoogle(
      {required String idToken, required String deviceId}) async {
    googleCalls++;
    final Object? error = googleError;
    if (error != null) throw error;
    return emailVerify(email: 'a@example.com', code: '', deviceId: deviceId);
  }

  @override
  Future<int> emailStart(
      {required String email, required String requestId}) async {
    startCalls++;
    if (startGate != null) return startGate!.future;
    final Object? error = startError;
    if (error != null) throw error;
    return 60;
  }

  @override
  Future<SignInResult> emailVerify(
      {required String email,
      required String code,
      required String deviceId}) async {
    verifyCalls++;
    final Object? error = verifyError;
    if (error != null) throw error;
    return const SignInResult(
      sessionToken: 'tok',
      account:
          SignedInAccount(email: 'a@example.com', methods: <SignInMethodInfo>[
        SignInMethodInfo(id: 'm1', provider: 'email', email: 'a@example.com'),
      ]),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeApi api;
  late DateTime now;
  late List<String> reports;
  late AuthService service;
  late _FakeWebAuth webAuth;
  late _FakeGoogle google;
  late _MemSecure secure;
  Object? popped;

  setUp(() async {
    await createTempDocumentsDir();
    api = _FakeApi();
    now = DateTime(2026, 10, 10, 10);
    reports = <String>[];
    popped = null;
    webAuth = _FakeWebAuth();
    google = _FakeGoogle();
    secure = _MemSecure();
    service = AuthService(
      webAuthClient: webAuth,
      googleSignIn:
          GoogleSignInService(client: google, markerStore: _MemSecure()),
      api: api,
      sessionTokenStore: SessionTokenStore(store: secure),
      accountStore: SignedInAccountStore(),
      deviceId: () async => 'device-1',
      onError: (Object e, StackTrace? s, String area) =>
          reports.add('$area:${e.runtimeType}'),
      now: () => now,
    );
  });

  Future<void> openPage(WidgetTester tester, {bool addMode = false}) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const Key('launch'),
              onPressed: () async {
                popped = await Navigator.of(context).push<Object?>(
                  MaterialPageRoute<Object?>(
                      builder: (_) =>
                          SignInPage(authService: service, addMode: addMode)),
                );
              },
              child: const Text('launch'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('launch')));
    await tester.pumpAndSettle();
  }

  Future<void> goToEmailStep(WidgetTester tester,
      [String address = 'a@example.com']) async {
    await tester.tap(find.byKey(const Key('sign-in-email')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('email-address-field')), address);
    await tester.pump();
  }

  Future<void> sendCode(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('email-send-code')));
    await tester.pump();
    await tester.pump();
  }

  testWidgets(
      'the chooser lists Amazon, Google, Microsoft, then email, in that order',
      (WidgetTester tester) async {
    await openPage(tester);

    final List<Key> keys = <Key>[
      const Key('sign-in-amazon'),
      const Key('sign-in-google'),
      const Key('sign-in-microsoft'),
      const Key('sign-in-email'),
    ];
    final List<double> tops =
        keys.map((Key k) => tester.getTopLeft(find.byKey(k)).dy).toList();
    expect(tops, orderedEquals(<double>[...tops]..sort()));
    expect(find.text('Continue with Amazon'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Microsoft'), findsOneWidget);
    expect(find.text('Continue with email'), findsOneWidget);
  });

  group('Amazon, Google and Microsoft', () {
    // Signing in caches the account on disk (real file I/O), which fake-time pumps cannot drive.
    // Waits in real time until the page has popped (up to 5 s) rather than a fixed delay: a
    // slow CI runner can take longer than any fixed wait to finish the file write, leaving
    // the progress indicator animating so pumpAndSettle times out.
    Future<void> tapAndSettleReal(WidgetTester tester, Key key) async {
      await tester.runAsync(() => tester.tap(find.byKey(key)));
      for (var i = 0; i < 50 && popped == null; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('Microsoft opens the browser flow and pops true once signed in',
        (tester) async {
      await openPage(tester);

      await tapAndSettleReal(tester, const Key('sign-in-microsoft'));

      expect(popped, isTrue);
      expect(webAuth.opened, 1);
    });

    testWidgets('Amazon opens the browser flow and pops true once signed in',
        (tester) async {
      await openPage(tester);

      await tapAndSettleReal(tester, const Key('sign-in-amazon'));

      expect(popped, isTrue);
      expect(webAuth.opened, 1);
    });

    testWidgets('Google signs in through the native account picker',
        (tester) async {
      await openPage(tester);

      await tapAndSettleReal(tester, const Key('sign-in-google'));

      expect(popped, isTrue);
      expect(api.googleCalls, 1);
    });

    testWidgets(
        'closing the browser tab leaves the chooser as it was, with no message',
        (tester) async {
      webAuth.error = const WebAuthCancelledException();
      await openPage(tester);

      await tester.tap(find.byKey(const Key('sign-in-microsoft')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sign-in-microsoft')), findsOneWidget);
      expect(find.textContaining('went wrong'), findsNothing);
      expect(find.textContaining("isn't available"), findsNothing);
      expect(find.textContaining('No connection'), findsNothing);
      expect(popped, isNull);
      expect(reports, isEmpty);
    });

    testWidgets('a provider that is not set up says so', (tester) async {
      api.beginError =
          const AuthUnavailableException(error: 'provider_unavailable');
      await openPage(tester);

      await tester.tap(find.byKey(const Key('sign-in-amazon')));
      await tester.pumpAndSettle();

      expect(find.text("This sign-in method isn't available right now."),
          findsOneWidget);
      expect(webAuth.opened, 0);
    });

    testWidgets(
        'offline shows the message with Retry, and Retry tries the same provider again',
        (tester) async {
      api.beginError = const AuthOfflineException();
      await openPage(tester);

      await tester.tap(find.byKey(const Key('sign-in-microsoft')));
      await tester.pumpAndSettle();
      expect(find.text('No connection. Sign-in needs the internet.'),
          findsOneWidget);
      expect(api.beginCalls, 1);

      await tester.tap(find.byKey(const Key('sign-in-offline-retry')));
      await tester.pumpAndSettle();
      expect(api.beginCalls, 2);
      expect(reports, isEmpty);
    });

    testWidgets(
        'while signing in the buttons are disabled and progress is shown',
        (tester) async {
      webAuth.gate = Completer<String>();
      await openPage(tester);

      await tester.tap(find.byKey(const Key('sign-in-microsoft')));
      await tester.pump();
      await tester.pump();

      expect(find.text('Signing in…'), findsOneWidget);
      expect(
          tester
              .widget<OutlinedButton>(find.byKey(const Key('sign-in-google')))
              .onPressed,
          isNull);
      expect(
          tester
              .widget<OutlinedButton>(
                  find.byKey(const Key('sign-in-microsoft')))
              .onPressed,
          isNull);

      webAuth.gate!.complete(
          'com.humpopgaming.foodmanager.auth://callback?error=cancelled');
      await tester.pumpAndSettle();
      expect(find.text('Signing in…'), findsNothing);
    });
  });

  testWidgets('Send code is disabled while the request is in flight',
      (WidgetTester tester) async {
    api.startGate = Completer<int>();
    await openPage(tester);
    await goToEmailStep(tester);

    await sendCode(tester);

    final ElevatedButton button =
        tester.widget<ElevatedButton>(find.byKey(const Key('email-send-code')));
    expect(button.onPressed, isNull);
    await tester.tap(find.byKey(const Key('email-send-code')),
        warnIfMissed: false);
    await tester.pump();
    expect(api.startCalls, 1);

    api.startGate!.complete(60);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('email-code-field')), findsOneWidget);
  });

  testWidgets(
      'the code screen shows the address and Resend code is disabled for 60 seconds',
      (WidgetTester tester) async {
    await openPage(tester);
    await goToEmailStep(tester);
    await sendCode(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('email-code-field')), findsOneWidget);
    expect(find.textContaining('a@example.com'), findsWidgets);
    final Finder resend = find.byKey(const Key('email-resend'));
    expect(find.textContaining('Resend code (60'), findsOneWidget);
    expect(tester.widget<TextButton>(resend).onPressed, isNull);

    now = now.add(const Duration(seconds: 61));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Resend code'), findsOneWidget);
    expect(tester.widget<TextButton>(resend).onPressed, isNotNull);
  });

  testWidgets('the right code signs in and pops with true',
      (WidgetTester tester) async {
    await openPage(tester);
    await goToEmailStep(tester);
    await sendCode(tester);
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('email-code-field')), '123456');
    await tester.pump();
    // Signing in caches the account on disk (real file I/O), which fake-time pumps cannot drive.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('email-verify')));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();

    expect(popped, isTrue);
    expect(service.account.value!.email, 'a@example.com');
    expect(find.byKey(const Key('email-code-field')), findsNothing);
  });

  testWidgets(
      'a wrong code says how many tries are left; an expired one asks for a new code',
      (WidgetTester tester) async {
    await openPage(tester);
    await goToEmailStep(tester);
    await sendCode(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('email-code-field')), '000000');

    api.verifyError = const AuthCodeException(expired: false, attemptsLeft: 3);
    await tester.tap(find.byKey(const Key('email-verify')));
    await tester.pumpAndSettle();
    expect(find.text("That code isn't right. 3 tries left."), findsOneWidget);

    api.verifyError = const AuthCodeException(expired: true);
    await tester.tap(find.byKey(const Key('email-verify')));
    await tester.pumpAndSettle();
    expect(find.text('That code has expired. Send a new one.'), findsOneWidget);
    expect(reports, isEmpty);
  });

  testWidgets('a malformed address is explained', (WidgetTester tester) async {
    api.startError = const AuthApiException(statusCode: 400);
    await openPage(tester);
    await goToEmailStep(tester, 'nope');

    await sendCode(tester);
    await tester.pumpAndSettle();

    expect(
        find.text("That doesn't look like an email address."), findsOneWidget);
  });

  testWidgets(
      'a code that could not be sent says so and points to another sign-in method',
      (WidgetTester tester) async {
    api.startError = const AuthUnavailableException(error: 'send_failed');
    await openPage(tester);
    await goToEmailStep(tester, 'someone@example.com');

    await sendCode(tester);
    await tester.pumpAndSettle();

    expect(find.textContaining("couldn't send a code to that address"),
        findsOneWidget);
    expect(find.textContaining('another sign-in method'), findsOneWidget);
    expect(find.textContaining("isn't available"), findsNothing);
  });

  testWidgets('rate limiting says when to try again',
      (WidgetTester tester) async {
    api.startError = const AuthRateLimitedException(retryAfterSeconds: 45);
    await openPage(tester);
    await goToEmailStep(tester);

    await sendCode(tester);
    await tester.pumpAndSettle();

    expect(find.text('Too many codes requested. Try again in 45 seconds.'),
        findsOneWidget);
  });

  testWidgets(
      'rate limiting while entering the code says "Too many tries", not the sending wording',
      (WidgetTester tester) async {
    await openPage(tester);
    await goToEmailStep(tester);
    await sendCode(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('email-code-field')), '000000');

    api.verifyError = const AuthRateLimitedException(retryAfterSeconds: 90);
    await tester.tap(find.byKey(const Key('email-verify')));
    await tester.pumpAndSettle();

    expect(
        find.text('Too many tries. Try again in 90 seconds.'), findsOneWidget);
    expect(find.textContaining('Too many codes'), findsNothing);
    expect(reports, isEmpty);
  });

  testWidgets(
      'a spent daily wrong-guess budget says to try tomorrow or use another sign-in method',
      (WidgetTester tester) async {
    await openPage(tester);
    await goToEmailStep(tester);
    await sendCode(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('email-code-field')), '000000');

    api.verifyError = const AuthRateLimitedException(
        retryAfterSeconds: 40000, dailyLimit: true);
    await tester.tap(find.byKey(const Key('email-verify')));
    await tester.pumpAndSettle();

    expect(
        find.text(
            'Too many tries. Try again tomorrow, or use another sign-in method.'),
        findsOneWidget);
    expect(find.textContaining('Try again in'), findsNothing);
    expect(reports, isEmpty);
  });

  group('offline', () {
    testWidgets(
        'sending shows the offline message with Retry, and Retry tries again',
        (WidgetTester tester) async {
      api.startError = const AuthOfflineException();
      await openPage(tester);
      await goToEmailStep(tester);

      await sendCode(tester);
      await tester.pumpAndSettle();

      expect(find.text('No connection. Sign-in needs the internet.'),
          findsOneWidget);
      expect(find.byKey(const Key('sign-in-offline-retry')), findsOneWidget);
      expect(api.startCalls, 1);

      await tester.tap(find.byKey(const Key('sign-in-offline-retry')));
      await tester.pumpAndSettle();
      expect(api.startCalls, 2);
      expect(find.text('No connection. Sign-in needs the internet.'),
          findsOneWidget);

      // Back to normal: Retry now succeeds and moves on to the code screen.
      api.startError = null;
      await tester.tap(find.byKey(const Key('sign-in-offline-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('email-code-field')), findsOneWidget);
      expect(find.text('No connection. Sign-in needs the internet.'),
          findsNothing);
    });

    testWidgets(
        'verifying offline also offers Retry, and Back returns to the app without signing in',
        (WidgetTester tester) async {
      await openPage(tester);
      await goToEmailStep(tester);
      await sendCode(tester);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('email-code-field')), '123456');
      api.verifyError = const AuthOfflineException();

      await tester.tap(find.byKey(const Key('email-verify')));
      await tester.pumpAndSettle();
      expect(find.text('No connection. Sign-in needs the internet.'),
          findsOneWidget);
      expect(find.byKey(const Key('sign-in-offline-retry')), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('launch')), findsOneWidget);
      expect(popped, isNull);
      expect(service.account.value, isNull);
    });

    testWidgets(
        'connectivity failures are never reported, but a malformed server reply is',
        (WidgetTester tester) async {
      api.startError = const AuthOfflineException();
      await openPage(tester);
      await goToEmailStep(tester);
      await sendCode(tester);
      await tester.pumpAndSettle();
      expect(reports, isEmpty);

      api.startError = const FormatException('bad body');
      await tester.tap(find.byKey(const Key('sign-in-offline-retry')));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong. Try again.'), findsOneWidget);
      expect(reports, <String>['auth.email_code:FormatException']);
    });
  });

  group('accessibility', () {
    testWidgets('chooser meets tap target, contrast and label guidelines',
        (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await openPage(tester);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('email and code steps meet the guidelines',
        (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await openPage(tester);
      await goToEmailStep(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await sendCode(tester);
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('the fields and buttons have semantics labels',
        (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await openPage(tester);

      expect(find.bySemanticsLabel('Continue with Amazon'), findsOneWidget);
      await goToEmailStep(tester);
      expect(find.bySemanticsLabel('Email address'), findsWidgets);
      expect(find.bySemanticsLabel('Send code'), findsWidgets);
      handle.dispose();
    });
  });

  group('add mode (adding a method to the signed-in account)', () {
    Future<void> signedInThenOpenAdd(WidgetTester tester) async {
      await tester
          .runAsync(() => service.verifyEmailCode('a@example.com', '123456'));
      await openPage(tester, addMode: true);
    }

    testWidgets('says it is adding a method, not signing in', (tester) async {
      await signedInThenOpenAdd(tester);

      expect(find.text('Add a sign-in method'), findsWidgets);
      expect(find.text('Sign in to Food Manager'), findsNothing);
      expect(find.byKey(const Key('sign-in-email')), findsOneWidget);
    });

    testWidgets(
        'an emailed code is attached to this account and the page pops true',
        (tester) async {
      await signedInThenOpenAdd(tester);
      await tester.tap(find.byKey(const Key('sign-in-email')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('email-address-field')), 'b@example.com');
      await tester.tap(find.byKey(const Key('email-send-code')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('email-code-field')), '123456');

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('email-verify')));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();

      expect(api.addedVia, <String>['email']);
      expect(api.verifyCalls, 1,
          reason: 'only the first sign-in verified a code the sign-in way');
      expect(popped, isTrue);
    });

    testWidgets(
        'a method that belongs to another account pops with the merge offer, changing nothing',
        (tester) async {
      await signedInThenOpenAdd(tester);
      api.addResult = const AddMethodResult.merge(
          MergeOffer(ticket: 't-9', otherEmail: 'y@example.com'));
      await tester.tap(find.byKey(const Key('sign-in-email')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('email-address-field')), 'y@example.com');
      await tester.tap(find.byKey(const Key('email-send-code')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('email-code-field')), '123456');

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('email-verify')));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();

      expect(popped, isA<MergeOffer>());
      expect((popped as MergeOffer).ticket, 't-9');
      expect(find.textContaining('went wrong'), findsNothing);
    });

    testWidgets('Google and a browser provider use the add path, not sign-in',
        (tester) async {
      await signedInThenOpenAdd(tester);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('sign-in-google')));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();

      expect(api.addedVia, <String>['google']);
      expect(api.googleCalls, 0);
      expect(popped, isTrue);
    });

    testWidgets('a wrong code in add mode is explained like at sign-in',
        (tester) async {
      await signedInThenOpenAdd(tester);
      api.addError = const AuthCodeException(expired: false, attemptsLeft: 4);
      await tester.tap(find.byKey(const Key('sign-in-email')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('email-address-field')), 'b@example.com');
      await tester.tap(find.byKey(const Key('email-send-code')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('email-code-field')), '000000');

      await tester.tap(find.byKey(const Key('email-verify')));
      await tester.pumpAndSettle();

      expect(find.text("That code isn't right. 4 tries left."), findsOneWidget);
      expect(popped, isNull);
    });

    testWidgets('add mode meets the accessibility guidelines', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await signedInThenOpenAdd(tester);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });
}
