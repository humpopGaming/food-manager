import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('tapping the account icon in the My Lists header opens Settings (issue #42)', (tester) async {
    final AppServices services = AppServices();
    bool settingsOpened = false;

    await pumpWithRealIO(
      tester,
      MaterialApp(
        home: ListsHomePage(
          services: services,
          onOpenSettings: () => settingsOpened = true,
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('Account'));
    await settleRealIO(tester);

    expect(settingsOpened, isTrue, reason: 'tapping the account icon should route to Settings via onOpenSettings');
  });

  testWidgets('account icon has an "Account" tooltip, matching the context menu button convention', (tester) async {
    final AppServices services = AppServices();

    await pumpWithRealIO(
      tester,
      MaterialApp(
        home: ListsHomePage(
          services: services,
          onOpenSettings: () {},
        ),
      ),
    );

    expect(
      find.byTooltip('Account'),
      findsOneWidget,
      reason: 'the account button should have a Tooltip, like the adjacent context menu button',
    );
  });
}
