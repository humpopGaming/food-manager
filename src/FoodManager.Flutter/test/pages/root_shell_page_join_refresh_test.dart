import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/invite_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

/// Saves the joined list only once [answer] completes, like a server on a slow connection.
class _SlowInvites implements InviteService {
  _SlowInvites(this._services);
  final AppServices _services;
  final Completer<void> answer = Completer<void>();
  bool asked = false;

  @override
  Future<RedeemResult> redeemInvite(String code) async {
    asked = true;
    await answer.future;
    final ShoppingList list = await _services.listRepository.create('Family Shop');
    return RedeemResult(householdId: 'h1', listId: list.id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Services extends AppServices {
  @override
  late final _SlowInvites inviteService = _SlowInvites(this);
}

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  testWidgets('a join that finishes after switching to My Lists still shows the list there', (tester) async {
    final _Services services = _Services();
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
