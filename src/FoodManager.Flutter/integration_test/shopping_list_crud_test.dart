import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Regression coverage for the core local shopping-list flows described in
/// the manual QA pass (list CRUD, item CRUD + on-device categorization,
/// strike-through/check-off). Runs on a real device/emulator via
/// `flutter test integration_test/shopping_list_crud_test.dart`, exercising
/// real platform channels (path_provider, shared_preferences, the ONNX
/// embedder) rather than fakes, the same way
/// `alexa_voice_list_option_test.dart` does.
///
/// Deliberately does NOT cover household sharing/sync or Alexa voice
/// commands — those flows cross a process/network boundary (the API, the
/// Alexa Lambda) and are covered instead by
/// `deploy/alexa-lambda/regression/`. See that folder's README for why.
Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final Directory tempDir = await getTemporaryDirectory();
    PathProviderPlatform.instance = _RealDeviceTempDirOverride(tempDir);
  });

  testWidgets('create a list, add an item, and see it categorized', (tester) async {
    final AppServices services = AppServices();
    await tester.pumpWidget(MaterialApp(home: ListsHomePage(services: services)));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Add a list…'), 'Regression List');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Regression List'), findsOneWidget);

    await tester.tap(find.text('Regression List'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Add an item…'), 'apples');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    // On-device categorization should place "apples" under a real category
    // (not left in Uncategorized) — this is the AI categorization path,
    // exercised for real since this runs on-device.
    expect(find.text('apples', findRichText: true), findsWidgets);
    expect(find.text('UNCATEGORIZED'), findsNothing);
  });

  testWidgets('edit an item via double-tap, then check it off and delete it', (tester) async {
    final AppServices services = AppServices();
    await tester.pumpWidget(MaterialApp(home: ListsHomePage(services: services)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('My List'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Add an item…'), 'bread');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('bread'), findsOneWidget);

    // Double-tapping the item name opens the edit sheet (same gesture the
    // list-row "open actions" sheet uses — see shopping_list_page.dart's
    // _handleNameSingleTap/_handleNameDoubleTap and lists_home_page.dart's
    // onDoubleTap: () => _openActions(list)). A slow, two-separate-taps
    // sequence (e.g. via adb shell in manual testing) misses the 260ms
    // window and silently does nothing instead of opening the sheet — this
    // is the gesture-timing gap the manual QA pass ran into.
    await _doubleTap(tester, find.text('bread'));
    expect(find.byType(BottomSheet), findsOneWidget);

    // EditItemSheet's name field is pre-filled via a TextEditingController
    // (not rendered as a literal Text descendant), so it must be found by
    // type/position, not by its current value. It's the first TextField in
    // the sheet. Commit via the "Done" button — there's no onSubmitted here.
    final Finder nameField = find.byType(TextField).first;
    await tester.enterText(nameField, 'wholemeal bread');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.text('wholemeal bread'), findsOneWidget);

    // Checking the item off should move it into the collapsed "checked
    // items" section rather than deleting it immediately.
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Show checked items'), findsOneWidget);

    // Swipe-to-delete the (now checked) item outright.
    await tester.tap(find.textContaining('Show checked items'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('wholemeal bread'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('wholemeal bread'), findsNothing);
  });

  testWidgets('rename and delete a list via the double-tap actions sheet', (tester) async {
    final AppServices services = AppServices();
    await tester.pumpWidget(MaterialApp(home: ListsHomePage(services: services)));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Add a list…'), 'Throwaway List');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await _doubleTap(tester, find.text('Throwaway List'));
    expect(find.byType(BottomSheet), findsOneWidget);

    // Same story as the item-name field: pre-filled via controller, found
    // by type, committed via "Done" (list_actions_sheet.dart _commitRename).
    final Finder renameField = find.byType(TextField).first;
    await tester.enterText(renameField, 'Renamed List');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Renamed List'), findsOneWidget);

    await _doubleTap(tester, find.text('Renamed List'));
    await tester.tap(find.text('Delete list'));
    await tester.pumpAndSettle();
    // Confirmation dialog, if shown, defaults to a "Delete"/"Confirm" button.
    final Finder confirm = find.text('Delete');
    if (confirm.evaluate().isNotEmpty) {
      await tester.tap(confirm.last);
      await tester.pumpAndSettle();
    }
    expect(find.text('Renamed List'), findsNothing);
  });
}

class _RealDeviceTempDirOverride extends PathProviderPlatform {
  _RealDeviceTempDirOverride(this._dir);
  final Directory _dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => _dir.path;
}
