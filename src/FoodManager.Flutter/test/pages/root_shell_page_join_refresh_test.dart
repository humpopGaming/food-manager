import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../slow_invites.dart';
import '../test_support.dart';

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  testWidgets('a join that finishes after switching to My Lists still shows the list there', (tester) async {
    final SlowInviteServices services = SlowInviteServices();
    await pumpWithRealIO(tester, MaterialApp(theme: FmAppTheme.light(), home: RootShellPage(services: services)));

    await tester.tap(find.text('Settings').last);
    await settleRealIO(tester);
    final Finder codeField =
        find.byWidgetPredicate((Widget w) => w is TextField && w.decoration?.hintText == 'Enter 5-digit code');
    await tester.ensureVisible(codeField);
    await tester.enterText(codeField, '04217');
    final Finder join = find.widgetWithText(ElevatedButton, 'Join');
    // Centred: at the top edge the shell's header would cover it.
    unawaited(Scrollable.ensureVisible(tester.element(join), alignment: 0.5));
    await tester.pump();
    await tester.tap(join);
    await tester.pump();
    expect(services.inviteService.asked, isTrue);

    await tester.tap(find.text('My Lists').last);
    await settleRealIO(tester);
    expect(find.text('Family Shop'), findsNothing, reason: 'the server has not answered yet');

    services.inviteService.answer.complete();
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Family Shop'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
