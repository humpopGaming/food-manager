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

AppServices _makeServices({GoogleAccount? account, HouseholdRepository? household}) => AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient(initialAccount: account)),
      householdRepositoryOverride: household ?? _FakeHouseholdRepository(),
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
    );

Future<void> _scrollToBottom(WidgetTester tester) async {
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  // Alone in its own file: it drives real file I/O with settleRealIO (see test_support.dart).
  testWidgets('deleting the account from About returns to Settings signed out, with a confirmation', (tester) async {
    final _FakeHouseholdRepository household = _FakeHouseholdRepository();
    final AppServices services = _makeServices(
      account: const GoogleAccount(email: 'alice@example.com', name: 'Alice'),
      household: household,
    );
    await tester.pumpWidget(MaterialApp(home: SettingsPage(services: services, feedbackService: _feedback(opens: true))));
    await tester.pumpAndSettle();
    await _scrollToBottom(tester);
    await tester.tap(find.byKey(const Key('settings-about-card')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(const Key('about-delete-account')), 200.0,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const Key('about-delete-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about-delete-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about-delete-confirm')));
    await settleRealIO(tester);
    await tester.pumpAndSettle();

    expect(household.deleteAccountCalled, isTrue);
    expect(find.text('About Food Manager'), findsNothing);
    expect(find.textContaining('Your account has been deleted'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });
}
