import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/invite_link_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

// Open-testing feedback: an invite link opens the app straight onto the join sheet, code filled in.
void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  testWidgets('a pending invite-link code opens the join sheet with the code filled in', (tester) async {
    final InviteLinkService links = InviteLinkService(
      sources: InviteLinkSources(
        initialLink: () async => null,
        linkStream: () => const Stream<Uri>.empty(),
        installReferrer: () async => null,
        referrerChecked: () async => true,
        markReferrerChecked: () async {},
      ),
    );
    final AppServices services = AppServices(inviteLinkService: links);

    await pumpWithRealIO(tester, MaterialApp(theme: FmAppTheme.light(), home: RootShellPage(services: services)));
    expect(find.byType(FmJoinSharedListSheet), findsNothing);

    links.pendingCode.value = '04217';
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(FmJoinSharedListSheet), findsOneWidget);
    for (int i = 0; i < 5; i++) {
      final TextField field = tester.widget<TextField>(find.byKey(Key('fm-join-shared-list-field-$i')));
      expect(field.controller!.text, '04217'[i]);
    }
    expect(links.pendingCode.value, isNull, reason: 'the code is offered once');

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
