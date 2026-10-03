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

    await tester.tap(find.byTooltip('Account'));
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

    // The Tooltip is the sole source of the "Account" accessible name — the wrapped
    // Icon must not carry its own semanticLabel too, which would otherwise announce
    // "Account" twice (once from the Icon's own semantics node, once from the
    // Tooltip's), matching how `_contextMenuButton`'s icon has no semanticLabel.
    final Icon icon = tester.widget<Icon>(
      find.descendant(of: find.byTooltip('Account'), matching: find.byIcon(Icons.person)),
    );
    expect(
      icon.semanticLabel,
      isNull,
      reason: 'the icon should not duplicate the Tooltip\'s "Account" accessible name',
    );
  });
}
