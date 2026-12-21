import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/settings_page.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/feedback_service.dart';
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

class _RecordingSink implements AnalyticsSink {
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

class _FakeHouseholdRepository extends HouseholdRepository {
  bool deleteAccountCalled = false;

  @override
  Future<VoiceLinkStatus> fetchVoiceLinkStatus(String googleIdToken) async =>
      throw HouseholdRequestException(statusCode: 400, body: 'x');

  @override
  Future<void> deleteAccount(String googleIdToken) async => deleteAccountCalled = true;
}

FeedbackService _feedback({required bool opens, List<Uri>? launched}) => FeedbackService(
      launch: (Uri uri) async {
        launched?.add(uri);
        return opens;
      },
      loadContext: () async => const FeedbackContext(
        appVersion: '0.1.0',
        buildNumber: '1',
        deviceModel: 'Test phone',
        osVersion: 'Android 15',
      ),
    );

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  AppServices makeServices({GoogleAccount? account, HouseholdRepository? household}) => AppServices(
        googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient(initialAccount: account)),
        householdRepositoryOverride: household ?? _FakeHouseholdRepository(),
        analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
      );

  Future<void> scrollToBottom(WidgetTester tester) async {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
  }

  testWidgets('Send feedback is the first entry, above every other card', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: makeServices(), feedbackService: _feedback(opens: true))));
    await tester.pumpAndSettle();

    final double feedbackY = tester.getTopLeft(find.byKey(const Key('settings-send-feedback'))).dy;
    // The feedback row must sit above every other card (Account first).
    expect(find.text('Send feedback'), findsOneWidget);
    expect(feedbackY, lessThan(tester.getTopLeft(find.text('Sign in')).dy));
  });

  testWidgets('dark mode is hidden for the initial launch: no Appearance card', (tester) async {
    expect(kDarkModeEnabled, isFalse);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: makeServices(), feedbackService: _feedback(opens: true))));
    await tester.pumpAndSettle();

    expect(find.text('Dark mode'), findsNothing);
    expect(find.text('Appearance'), findsNothing);
  });

  testWidgets('tapping Send feedback opens the mail app via the feedback service', (tester) async {
    final List<Uri> launched = <Uri>[];
    await tester.pumpWidget(
        MaterialApp(home: SettingsPage(services: makeServices(), feedbackService: _feedback(opens: true, launched: launched))));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-send-feedback')));
    await tester.pumpAndSettle();

    expect(launched.single.scheme, 'mailto');
    expect(launched.single.path, 'humpop.gaming@gmail.com');
  });

  testWidgets('with no mail app the user is told, and shown the address to write to', (tester) async {
    await tester.pumpWidget(
        MaterialApp(home: SettingsPage(services: makeServices(), feedbackService: _feedback(opens: false))));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-send-feedback')));
    await tester.pumpAndSettle();

    expect(find.textContaining('No email app found'), findsOneWidget);
    expect(find.textContaining('humpop.gaming@gmail.com'), findsOneWidget);
  });

  testWidgets('Settings itself shows no licences, no account deletion, no data & privacy card — but keeps the version',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: SettingsPage(
            services: makeServices(account: const GoogleAccount(email: 'alice@example.com', name: 'Alice')),
            feedbackService: _feedback(opens: true))));
    await tester.pumpAndSettle();
    await scrollToBottom(tester);

    expect(find.textContaining('Licenses'), findsNothing);
    expect(find.textContaining('licence'), findsNothing);
    expect(find.textContaining('Delete account'), findsNothing);
    expect(find.text('Data & Privacy'), findsNothing);
    expect(find.text('Share anonymous usage data'), findsNothing);
    expect(find.text('Version 0.1.0 (Build 1)'), findsOneWidget);
  });

  testWidgets('tapping the Food Manager card opens the About page', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: makeServices(), feedbackService: _feedback(opens: true))));
    await tester.pumpAndSettle();
    await scrollToBottom(tester);

    await tester.tap(find.byKey(const Key('settings-about-card')));
    await tester.pumpAndSettle();

    expect(find.text('About Food Manager'), findsOneWidget);
    expect(find.byKey(const Key('about-licenses')), findsOneWidget);
    expect(find.text('Share anonymous usage data'), findsOneWidget);
  });

  testWidgets('"How Food Manager works" starts the guided tour', (tester) async {
    final AppServices services = makeServices();
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services, feedbackService: _feedback(opens: true))));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-onboarding-tour')));
    await tester.pump();

    expect(services.guidedTour.isRunning, isTrue);
    services.guidedTour.skip();
  });

  testWidgets('tips can be turned off and on in Settings', (tester) async {
    final AppServices services = makeServices();
    await services.featureTips.hydrate();
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services, feedbackService: _feedback(opens: true))));
    await tester.pumpAndSettle();

    final Finder toggle = find.byKey(const Key('settings-tips-switch'));
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(services.featureTips.enabled, isFalse);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(services.featureTips.enabled, isTrue);
  });
}
