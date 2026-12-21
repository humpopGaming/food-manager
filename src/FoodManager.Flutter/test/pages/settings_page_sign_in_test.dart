import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/pages/settings_page.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/services/signed_in_account_store.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> v = <String, String>{};
  @override
  Future<String?> read(String k) async => v[k];
  @override
  Future<void> write(String k, String value) async => v[k] = value;
  @override
  Future<void> delete(String k) async => v.remove(k);
}

class _FakeGoogle implements GoogleAuthClient {
  _FakeGoogle({GoogleAccount? account}) : _current = account;
  GoogleAccount? _current;
  @override
  GoogleAccount? get currentAccount => _current;
  @override
  Future<GoogleAccount?> signIn() async => _current;
  @override
  Future<void> signOut() async => _current = null;
  @override
  Future<String?> idToken() async => _current == null ? null : 'id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

class _FakeHousehold extends HouseholdRepository {
  _FakeHousehold() : super();
  bool signOutCalled = false;
  Completer<void>? signOutGate;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async =>
      throw HouseholdRequestException(statusCode: 401, body: 'not signed in');

  @override
  Future<void> signOut({bool disconnectAlexa = false, String? googleIdToken}) async {
    final Completer<void>? gate = signOutGate;
    if (gate != null) await gate.future;
    signOutCalled = true;
  }
}

class _FakeAuthApi extends AuthApi {
  _FakeAuthApi() : super(baseUrl: 'http://127.0.0.1:1');
  @override
  Future<SignInResult> emailVerify({required String email, required String code, required String deviceId}) async =>
      const SignInResult(
        sessionToken: 'tok',
        account: SignedInAccount(email: 'zed@example.com', methods: <SignInMethodInfo>[
          SignInMethodInfo(id: 'm1', provider: 'email', email: 'zed@example.com'),
        ]),
      );
}

void main() {
  late AuthService authService;
  late _MemSecure secure;
  late _FakeHousehold household;

  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
    secure = _MemSecure();
    household = _FakeHousehold();
    authService = AuthService(
      api: _FakeAuthApi(),
      sessionTokenStore: SessionTokenStore(store: secure),
      accountStore: SignedInAccountStore(),
      deviceId: () async => 'device-1',
    );
  });

  AppServices makeServices({GoogleAccount? google}) => AppServices(
        googleSignInService: GoogleSignInService(client: _FakeGoogle(account: google)),
        householdRepositoryOverride: household,
        sessionTokenStore: SessionTokenStore(store: secure),
        authService: authService,
        analyticsService: AnalyticsService(settingsService: SettingsService(), enabled: true),
      );

  Future<void> pumpSettings(WidgetTester tester, AppServices services) async {
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services)));
    await tester.pumpAndSettle();
  }

  testWidgets('signed out: the account card offers "Sign in", which opens the sign-in page', (tester) async {
    await pumpSettings(tester, makeServices());

    expect(find.byKey(const Key('settings-sign-in')), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Sign in with Google'), findsNothing);

    await tester.tap(find.byKey(const Key('settings-sign-in')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sign-in-email')), findsOneWidget);
    expect(find.byKey(const Key('sign-in-amazon')), findsOneWidget);
  });

  testWidgets('signed in by email: shows "Signed in as <address>" and the method', (tester) async {
    final AppServices services = makeServices();
    await tester.runAsync(() => authService.verifyEmailCode('zed@example.com', '123456'));

    await pumpSettings(tester, services);

    expect(find.text('Signed in as'), findsOneWidget);
    expect(find.text('zed@example.com'), findsOneWidget);
    expect(find.text('Signed in with Email'), findsOneWidget);
    expect(find.byKey(const Key('settings-sign-in')), findsNothing);
  });

  testWidgets('signed in with a session: a "Linked sign-in methods" row opens the methods page', (tester) async {
    final AppServices services = makeServices();
    await tester.runAsync(() => authService.verifyEmailCode('zed@example.com', '123456'));
    await pumpSettings(tester, services);

    await tester.scrollUntilVisible(find.byKey(const Key('settings-linked-methods')), 200.0,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Linked sign-in methods'), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-linked-methods')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('linked-methods-add')), findsOneWidget);
    expect(find.text('Email · zed@example.com'), findsOneWidget);
  });

  testWidgets('there is no "Linked sign-in methods" row when signed out, or for a Google user without a session yet',
      (tester) async {
    await pumpSettings(tester, makeServices());
    expect(find.byKey(const Key('settings-linked-methods')), findsNothing);

    await pumpSettings(tester, makeServices(google: const GoogleAccount(email: 'alice@example.com', name: 'Alice')));
    expect(find.byKey(const Key('settings-linked-methods')), findsNothing);
  });

  testWidgets('an existing Google-signed-in user still shows as signed in', (tester) async {
    await pumpSettings(tester, makeServices(google: const GoogleAccount(email: 'alice@example.com', name: 'Alice')));

    expect(find.text('Signed in as'), findsOneWidget);
    expect(find.text('alice@example.com'), findsOneWidget);
    expect(find.text('Signed in with Google'), findsOneWidget);
    expect(find.text('Google Account connected'), findsNothing);
    expect(find.byKey(const Key('settings-sign-in')), findsNothing);
  });

  testWidgets('signing in from the page updates Settings without leaving it', (tester) async {
    final AppServices services = makeServices();
    await pumpSettings(tester, services);
    expect(find.text('Signed in as'), findsNothing);

    await tester.runAsync(() => authService.verifyEmailCode('zed@example.com', '123456'));
    await tester.pumpAndSettle();

    expect(find.text('Signed in as'), findsOneWidget);
    expect(find.text('zed@example.com'), findsOneWidget);
  });

  testWidgets('Sign out forgets the account, its session token and its cache', (tester) async {
    final AppServices services = makeServices();
    await tester.runAsync(() => authService.verifyEmailCode('zed@example.com', '123456'));
    await pumpSettings(tester, services);

    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Sign out'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();

    expect(household.signOutCalled, isTrue);
    expect(authService.account.value, isNull);
    expect(secure.v, isEmpty);
    await tester.scrollUntilVisible(find.byKey(const Key('settings-sign-in')), -300.0,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('settings-sign-in')), findsOneWidget);
  });

  testWidgets('the account caption wraps and is not in the muted outline colour', (tester) async {
    final AppServices services = makeServices();
    await tester.runAsync(() => authService.verifyEmailCode('zed@example.com', '123456'));
    await pumpSettings(tester, services);

    final Text caption = tester.widget<Text>(find.text('Signed in with Email'));
    expect(caption.maxLines, isNull);
    expect(caption.overflow, isNot(TextOverflow.ellipsis));
    final Color? color = caption.style?.color;
    expect(color, isNotNull);
    expect(color, isNot(FmColorScheme.resolve(Brightness.light).outline));
  });

  testWidgets('leaving Settings mid sign-out still clears the session token and cached account', (tester) async {
    final AppServices services = makeServices();
    household.signOutGate = Completer<void>();
    await tester.runAsync(() => authService.verifyEmailCode('zed@example.com', '123456'));
    await pumpSettings(tester, services);

    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pump();
    // The user leaves the page while the server is still being told.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.runAsync(() async {
      household.signOutGate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();

    expect(authService.account.value, isNull);
    expect(secure.v, isEmpty);
  });

  testWidgets('the account card meets the accessibility guidelines', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pumpSettings(tester, makeServices());

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
