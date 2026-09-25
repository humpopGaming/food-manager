import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Same seam `settings_page_test.dart`/`google_sign_in_service_test.dart` use
/// to avoid a real Google OAuth round trip — the thing under test here is
/// the app's own `restoreSession()` wiring, not the `google_sign_in` plugin
/// itself. [sessionToRestore] models "Google still remembers this user from
/// before" (what a real signed-in device would have); [_current] models
/// "signed in during this process" and is deliberately never set except by
/// [restoreSession], mirroring how the bug never called it before.
class _FakeGoogleAuthClient implements GoogleAuthClient {
  GoogleAccount? _current;
  GoogleAccount? sessionToRestore;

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
  Future<String?> idToken() async => 'fake-id-token';

  @override
  Future<GoogleAccount?> restoreSession() async {
    _current = sessionToRestore;
    return _current;
  }
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // Runs on a real Android device/emulator (unlike the widget-test version
  // of this scenario in test/pages/lists_home_page_alexa_option_test.dart),
  // exercising real platform channels for path_provider/shared_preferences
  // rather than fakes for those two. This is the Flutter/Android equivalent
  // of a Playwright end-to-end run: it drives the actual app on the actual
  // emulator `deploy/run.ps1` boots, not just Dart-side widget simulation.
  testWidgets(
    'double-tapping an owned list shows the Alexa toggle in the edit-list sheet once restoreSession() runs at startup',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final Directory tempDir = await (await getTemporaryDirectory()).createTemp('fm_alexa_');
      PathProviderPlatform.instance = _RealDeviceTempDirOverride(tempDir);

      final _FakeGoogleAuthClient client = _FakeGoogleAuthClient()
        ..sessionToRestore = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      final GoogleSignInService googleSignInService = GoogleSignInService(client: client);
      // Mirrors the call main.dart makes before runApp().
      await googleSignInService.restoreSession();

      final AppServices services = AppServices(googleSignInService: googleSignInService);
      await tester.pumpWidget(MaterialApp(home: ListsHomePage(services: services)));
      await tester.pumpAndSettle();

      await _doubleTap(tester, find.text('My List'));
      await tester.pumpAndSettle();

      // Post-redesign the voice-list option is the "Sync with Amazon Alexa"
      // switch in the edit-list sheet (was a "Set as Alexa voice list" menu row).
      expect(find.byKey(const Key('fm-edit-list-alexa-toggle')), findsOneWidget);
    },
  );
}

/// A no-op passthrough so this runs against the device's *real* documents
/// directory like any other installed app would — the fake used by the
/// pure-Dart widget tests (`test/test_support.dart`) exists only to dodge
/// platform channels, which are real and available here.
class _RealDeviceTempDirOverride extends PathProviderPlatform {
  _RealDeviceTempDirOverride(this._dir);
  final Directory _dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => _dir.path;

  @override
  Future<String?> getTemporaryPath() async => _dir.path;
}
