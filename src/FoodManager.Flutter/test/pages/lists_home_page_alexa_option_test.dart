import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/google_sign_in_service.dart';

import '../test_support.dart';

/// Distinguishes "signed in earlier in this same process" ([_current], set
/// by [signIn]) from "Google itself still remembers this user from a
/// previous app run" ([sessionToRestore], only surfaced by [restoreSession])
/// — the real plugin keeps exactly this distinction, and the regression this
/// file guards against only reproduces if the fake does too.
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

/// Two taps at the same location within `kDoubleTapTimeout` — how
/// `flutter_test` exercises an `InkWell.onDoubleTap` handler, since there is
/// no built-in `tester.doubleTap()`.
Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
}

void main() {
  setUp(createTempDocumentsDir);

  // Regression coverage for: double-tapping a list you own showed only
  // Duplicate/Share/Delete — never "Set as Alexa voice list" — even though
  // the user had already granted Google sign-in on a previous run. Root
  // cause was `GoogleSignInService.currentAccount` only ever reflecting an
  // explicit signIn() made *in the current process*; nothing rehydrated it
  // from the previously-granted session on startup, so every cold start
  // (including a fresh install/reinstall) looked signed-out to
  // `lists_home_page.dart`'s `_openActions`, which gates the option on
  // exactly that value.
  testWidgets(
    'double-tapping an owned list shows "Set as Alexa voice list" after restoreSession() runs at startup',
    (tester) async {
      final _FakeGoogleAuthClient client = _FakeGoogleAuthClient()
        ..sessionToRestore = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      final GoogleSignInService googleSignInService = GoogleSignInService(client: client);
      // Mirrors the call main.dart now makes before runApp().
      await googleSignInService.restoreSession();

      final AppServices services = AppServices(googleSignInService: googleSignInService);
      await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

      await _doubleTap(tester, find.text('My List'));
      await settleRealIO(tester);

      expect(find.text('Set as Alexa voice list'), findsOneWidget);
    },
  );

  testWidgets(
    'without restoreSession() at startup, a returning Google user is wrongly treated as signed out',
    (tester) async {
      final _FakeGoogleAuthClient client = _FakeGoogleAuthClient()
        ..sessionToRestore = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
      // Deliberately skips restoreSession() — reproduces the pre-fix bug.
      final GoogleSignInService googleSignInService = GoogleSignInService(client: client);

      final AppServices services = AppServices(googleSignInService: googleSignInService);
      await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

      await _doubleTap(tester, find.text('My List'));
      await settleRealIO(tester);

      expect(find.text('Set as Alexa voice list'), findsNothing);
      expect(find.text('Share list'), findsOneWidget);
      expect(find.text('Duplicate list'), findsOneWidget);
    },
  );
}
