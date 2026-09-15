import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

// Nav-model decision (2026-09-15, STITCH-HANDOVER.md §2.1/§2.6): opening a
// list keeps the bottom nav bar visible (ShoppingListPage is now IndexedStack
// content, not a pushed route), and the "My Lists" tab returns to Lists Home
// when tapped again instead of a per-list back arrow.
void main() {
  setUp(() async {
    await createTempDocumentsDir();
    // RootShellPage's IndexedStack builds every tab eagerly (including
    // Settings), which reads PackageInfo in initState — see
    // settings_page_test.dart's identical setup.
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  testWidgets(
    'opening a list keeps the bottom nav visible, and tapping "My Lists" again returns to Lists Home',
    (tester) async {
      final AppServices services = AppServices();

      await pumpWithRealIO(
        tester,
        MaterialApp(home: RootShellPage(services: services)),
      );

      expect(find.text('My List'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);

      await tester.tap(find.text('My List'));
      await settleRealIO(tester);
      await tester.pump(const Duration(milliseconds: 400));

      // Now viewing the list's own contents — its app bar is the static "My
      // Lists" title (§2.1) — with the bottom nav bar still visible.
      expect(find.widgetWithText(AppBar, 'My Lists'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);

      await tester.tap(
        find.descendant(of: find.byType(NavigationBar), matching: find.text('My Lists')),
      );
      await settleRealIO(tester);
      await tester.pump(const Duration(milliseconds: 400));

      // Back at Lists Home.
      expect(find.text('My List'), findsOneWidget);

      // Tear down the whole tree so every page's dispose() runs (in
      // particular ShoppingListPage's periodic auto-delete-sweep Timer)
      // before the test ends.
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
