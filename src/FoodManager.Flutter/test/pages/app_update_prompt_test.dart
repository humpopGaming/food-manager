import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/theme.dart';
import 'package:food_manager/pages/app_update_prompt.dart';
import 'package:food_manager/services/app_update_service.dart';

class _DownloadedPlatform implements AppUpdatePlatform {
  int installs = 0;

  @override
  Future<AppUpdateCheck> check() async =>
      const AppUpdateCheck(available: true, flexibleAllowed: true, downloaded: true);

  @override
  Future<bool> startDownload() async => true;

  @override
  Stream<AppUpdateDownloadState> downloadStates() => const Stream<AppUpdateDownloadState>.empty();

  @override
  Future<void> install() async => installs++;
}

void main() {
  late _DownloadedPlatform platform;
  late AppUpdateService service;
  late AppUpdatePrompter prompter;
  final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

  Future<void> pumpApp(WidgetTester tester) async {
    platform = _DownloadedPlatform();
    service = AppUpdateService(platform: platform);
    prompter = AppUpdatePrompter(service: service, messengerKey: messengerKey)..start();
    addTearDown(() {
      prompter.dispose();
      service.dispose();
    });
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      scaffoldMessengerKey: messengerKey,
      home: const Scaffold(body: Text('list')),
    ));
  }

  testWidgets('no bar until an update has downloaded', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(find.text('A new version is ready'), findsNothing);
  });

  testWidgets('a downloaded update shows the bar, and Restart installs it', (WidgetTester tester) async {
    await pumpApp(tester);
    await service.checkForUpdate();
    await tester.pumpAndSettle();
    expect(find.text('A new version is ready'), findsOneWidget);

    await tester.tap(find.text('RESTART'));
    await tester.pumpAndSettle();
    expect(platform.installs, 1);
  });

  testWidgets('Later hides the bar without installing', (WidgetTester tester) async {
    await pumpApp(tester);
    await service.checkForUpdate();
    await tester.pumpAndSettle();

    await tester.tap(find.text('LATER'));
    await tester.pumpAndSettle();
    expect(find.text('A new version is ready'), findsNothing);
    expect(platform.installs, 0);
    expect(service.readyToInstall.value, isFalse);
  });

  testWidgets('the Restart button is a full-size tap target', (WidgetTester tester) async {
    await pumpApp(tester);
    await service.checkForUpdate();
    await tester.pumpAndSettle();
    expect(tester.getSize(find.ancestor(of: find.text('RESTART'), matching: find.byType(TextButton))).height,
        greaterThanOrEqualTo(48));
  });
}
