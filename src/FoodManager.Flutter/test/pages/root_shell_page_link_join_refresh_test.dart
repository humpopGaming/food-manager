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

  testWidgets('a link join that finishes after its sheet was closed still shows the list', (tester) async {
    final SlowInviteServices services = SlowInviteServices();
    await pumpWithRealIO(tester, MaterialApp(theme: FmAppTheme.light(), home: RootShellPage(services: services)));
    services.inviteLinkService.pendingCode.value = '04217';
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Join list'));
    await tester.pump();
    expect(services.inviteService.asked, isTrue);
    Navigator.of(tester.element(find.byType(FmJoinSharedListSheet))).pop();
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(FmJoinSharedListSheet), findsNothing);
    expect(find.text('Family Shop'), findsNothing, reason: 'the server has not answered yet');

    services.inviteService.answer.complete();
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Family Shop'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
