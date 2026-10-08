import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

// Found 2026-10-08 on the emulator: in the real app ShoppingListPage is not a pushed route, it is
// the first tab's content inside RootShellPage (STITCH-HANDOVER.md §2.1). Telling the page "this
// list is gone" by popping the Navigator therefore did nothing: the list was deleted from storage,
// the message appeared, and the user stayed looking at a list that no longer existed. The page
// now reports it through `onListGone`; this checks the shell handles that by returning to Lists
// Home. (That the sync reports it at the right moments is covered in
// `shopping_list_page_syncs_from_server_test.dart`.)
void main() {
  setUp(() async {
    await createTempDocumentsDir();
    // RootShellPage builds every tab eagerly (including Settings), which reads PackageInfo.
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  testWidgets('when the open list is gone, the shell takes the user back to Lists Home', (tester) async {
    final AppServices services = AppServices();

    await pumpWithRealIO(tester, MaterialApp(home: RootShellPage(services: services)));
    await tester.tap(find.text('My List'));
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    // Viewing the list itself, bottom nav still there.
    expect(find.widgetWithText(AppBar, 'My List'), findsOneWidget);
    final ShoppingListPage page = tester.widget<ShoppingListPage>(find.byType(ShoppingListPage));
    expect(page.onListGone, isNotNull, reason: 'the shell must hand the page a way to leave');

    page.onListGone!();
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.widgetWithText(AppBar, 'My List'), findsNothing, reason: 'no longer showing the list');
    expect(find.text('Start a Fresh List'), findsOneWidget, reason: 'back on Lists Home');
    expect(find.byType(NavigationBar), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
