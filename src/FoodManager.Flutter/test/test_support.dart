import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/services/signed_in_account_store.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An in-memory [SignedInAccountStore] for widget tests. The real one writes a JSON file, and file
/// I/O chained across the widget tester's fake-time zone does not complete unless every call is
/// wrapped in `tester.runAsync`; tests that are not about the cache use this instead.
class InMemorySignedInAccountStore extends SignedInAccountStore {
  SignedInAccount? _stored;

  @override
  Future<SignedInAccount?> read() async => _stored;

  @override
  Future<void> write(SignedInAccount account) async => _stored = account;

  @override
  Future<void> clear() async => _stored = null;
}

/// Redirects `path_provider` to a fresh temp directory for the duration of a
/// test, so repository tests don't touch the real app documents directory.
class FakePathProviderPlatform extends PathProviderPlatform {
  FakePathProviderPlatform(this.directory);

  final Directory directory;

  @override
  Future<String?> getApplicationDocumentsPath() async => directory.path;
}

Future<Directory> createTempDocumentsDir() async {
  final Directory dir = await Directory.systemTemp.createTemp('food_manager_test_');
  PathProviderPlatform.instance = FakePathProviderPlatform(dir);
  // SettingsService (read from ShoppingListPage/CategoryManagementPage) calls
  // SharedPreferences.getInstance(), which otherwise hangs forever waiting on
  // a platform-channel response no test host ever sends.
  SharedPreferences.setMockInitialValues(<String, Object>{});
  return dir;
}

/// Pumps [widget], then lets any real (non-fake-time) async work started in
/// `initState` — e.g. repository/`rootBundle` file I/O — actually resolve
/// before returning. `testWidgets`'s default binding runs test bodies in a
/// fake-time zone where a bare `await tester.pump()`/`pumpAndSettle()` does
/// **not** drive genuine `dart:io`/asset-loading futures to completion (they
/// hang indefinitely); `tester.runAsync` steps outside that zone just long
/// enough for them to finish, and the plain `pump()` afterward then reflects
/// whatever `setState` that work triggered.
Future<void> pumpWithRealIO(WidgetTester tester, Widget widget) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(widget);
    await Future<void>.delayed(const Duration(milliseconds: 800));
  });
  await tester.pump();
}

/// Lets real (non-fake-time) async work — e.g. repository/`rootBundle` file
/// I/O triggered by a prior interaction's callback (tap/drag/submit) —
/// actually resolve and be reflected in the widget tree.
///
/// A *single* `tester.runAsync(delay)` call is not reliable here: it only
/// drives to completion work that is itself *started inside* that call, and
/// a Future already pending from an earlier gesture's callback (created back
/// in the fake-time zone) isn't rescued by it. Alternating short pumps with
/// short `runAsync` excursions repeatedly is what actually lets such a
/// pending Future progress and its resulting `setState` land.
///
/// That repetition has a cost: calling `runAsync` many times in one test
/// leaves this Flutter SDK's test binding unable to service real async work
/// in whichever `testWidgets` case runs *next* in the same file. Any test
/// using this helper for an interaction (not just initial pump) must
/// therefore live alone in its own file — see the `lists_home_page_*_test.dart`
/// split.
/// Each real I/O hop (open, write, flush, rename…) needs its own cycle; a
/// JsonStore save is several hops, hence 40.
Future<void> settleRealIO(WidgetTester tester, {int cycles = 40, Duration step = const Duration(milliseconds: 50)}) async {
  for (int i = 0; i < cycles; i++) {
    await tester.pump(step);
    await tester.runAsync(() => Future<void>.delayed(step));
  }
}

/// [settleRealIO], but it stops as soon as [done] is true, and allows up to [maxCycles] (10 s at
/// the default step) for it. A fixed cycle count that is enough on a fast machine can be too few on
/// a slow CI runner (`voice_list_gap_dialog_offline_test.dart` failed that way, 2026-12-14). The
/// caller's `expect` still decides; this only waits. Same one-test-per-file rule as [settleRealIO].
Future<void> settleRealIOUntil(
  WidgetTester tester,
  bool Function() done, {
  int maxCycles = 200,
  Duration step = const Duration(milliseconds: 50),
}) async {
  for (int i = 0; i < maxCycles && !done(); i++) {
    await tester.pump(step);
    await tester.runAsync(() => Future<void>.delayed(step));
  }
  await tester.pump();
}
