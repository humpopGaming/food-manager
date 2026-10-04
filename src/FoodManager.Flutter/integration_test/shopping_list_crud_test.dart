import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Regression coverage for the core local shopping-list flows: list CRUD,
/// item add + on-device categorisation, strike-through, and Delete. Runs on a
/// real device/emulator via
/// `flutter test integration_test/shopping_list_crud_test.dart`, exercising
/// real platform channels (path_provider, shared_preferences, the ONNX
/// embedder) rather than fakes.
///
/// Deliberately does NOT cover household sharing/sync or Alexa voice
/// commands — those cross a process/network boundary and are covered by
/// `deploy/alexa-lambda/regression/`.
///
/// Finders match the post-redesign UI (spec 014): the add-list field is the
/// only `TextField` on Lists Home, the add-item field is keyed
/// `fm-add-item-bar-name`, and the list Delete flow lives in the edit-list
/// sheet ("Delete List" → "Delete Forever").
/// Double-taps [finder] and retries the two-tap sequence until [confirm] appears. A single
/// attempt occasionally misses Flutter's real-time double-tap recognition window on a loaded
/// device (the on-device embedder running inference, the list's sync-polling timer competing
/// for the UI thread) — found live 2026-10-04 (issue #54): under `ff regression`'s full suite
/// sequence this failed the "edit → delete" scenario 2/2 times with `ensureVisible` throwing on
/// a sheet that never opened, but passed standalone with nothing else loading the device.
Future<void> _doubleTap(WidgetTester tester, Finder finder, {required Finder confirm, int maxAttempts = 3}) async {
  for (int attempt = 1; attempt <= maxAttempts; attempt++) {
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder);
    await tester.pumpAndSettle();
    if (confirm.evaluate().isNotEmpty) return;
    if (attempt == maxAttempts) {
      throw TestFailure('Double-tap on $finder never produced $confirm after $maxAttempts attempts');
    }
    // Let whatever background work caused this attempt to miss (categorisation, a sync tick)
    // finish before retrying, so the retry isn't just racing the same transient load again.
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// Waits (in real time) for [finder] to match. The list page loads its data
/// asynchronously and runs a periodic sweep timer, so `pumpAndSettle` alone
/// returns before the content exists.
Future<void> _waitFor(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 15)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      throw TestFailure('Timed out waiting for $finder');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Waits (in real time) for [finder] to stop matching, e.g. after a delete is saved.
Future<void> _waitForGone(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 15)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isNotEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      throw TestFailure('Timed out waiting for $finder to disappear');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _addList(WidgetTester tester, String name) async {
  await tester.enterText(find.byType(TextField), name);
  await tester.pump();
  await tester.tap(find.byIcon(Icons.add));
  // The list appears once its save finishes, not on the next frame.
  await _waitFor(tester, find.text(name));
}

Future<void> _addItem(WidgetTester tester, String name) async {
  await _waitFor(tester, find.byKey(const Key('fm-add-item-bar-name')));
  await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), name);
  await tester.pump();
  await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
  // The page capitalises the first letter of an added item.
  await _waitFor(tester, find.text(name[0].toUpperCase() + name.substring(1), findRichText: true));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final Directory root = await getTemporaryDirectory();
    // A fresh directory per test so persisted lists never leak between cases.
    final Directory fresh = await root.createTemp('fm_crud_');
    PathProviderPlatform.instance = _FreshDirPathProvider(fresh);
  });

  testWidgets('create a list, add an item, and see it categorised', (tester) async {
    final AppServices services = AppServices();
    await tester.pumpWidget(MaterialApp(home: ListsHomePage(services: services)));
    await tester.pumpAndSettle();

    await _addList(tester, 'Regression List');
    expect(find.text('Regression List'), findsOneWidget);

    await tester.tap(find.text('Regression List'));
    await tester.pumpAndSettle();

    await _addItem(tester, 'apples');

    // On-device categorisation should place "apples" under a real category,
    // not leave it in Uncategorised. This is the AI path, exercised for real.
    expect(find.text('Apples', findRichText: true), findsWidgets);
    expect(
      find.byWidgetPredicate((Widget w) => w is Text && (w.data ?? '').toLowerCase().contains('uncategori')),
      findsNothing,
    );
  });

  testWidgets('edit an item via double-tap, strike it through, then delete it', (tester) async {
    final AppServices services = AppServices();
    await tester.pumpWidget(MaterialApp(home: ListsHomePage(services: services)));
    await tester.pumpAndSettle();

    await _waitFor(tester, find.text('My List'));
    await tester.tap(find.text('My List'));
    await tester.pumpAndSettle();

    await _addItem(tester, 'bread');
    expect(find.text('Bread', findRichText: true), findsOneWidget);

    // Double-tapping the item name opens the edit sheet.
    await _doubleTap(tester, find.text('Bread', findRichText: true), confirm: find.text('Edit Item'));
    expect(find.text('Edit Item'), findsOneWidget);

    // Scope to the sheet: the add-item bar's TextField sits behind it.
    final Finder nameField = find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)).first;
    await tester.enterText(nameField, 'wholemeal bread');
    await tester.pump();
    await tester.tap(find.text('Save Changes'));
    await _waitForGone(tester, find.text('Edit Item'));
    expect(find.text('wholemeal bread', findRichText: true), findsOneWidget);

    // Delete Item from the edit sheet removes it outright.
    await _doubleTap(tester, find.text('wholemeal bread', findRichText: true), confirm: find.text('Delete Item'));
    await tester.ensureVisible(find.text('Delete Item'));
    await tester.tap(find.text('Delete Item'));
    await _waitForGone(tester, find.text('wholemeal bread', findRichText: true));
    expect(find.text('wholemeal bread', findRichText: true), findsNothing);
  });

  testWidgets('delete a list via the edit-list sheet', (tester) async {
    final AppServices services = AppServices();
    await tester.pumpWidget(MaterialApp(home: ListsHomePage(services: services)));
    await tester.pumpAndSettle();

    await _addList(tester, 'Throwaway List');
    expect(find.text('Throwaway List'), findsOneWidget);

    await _doubleTap(tester, find.text('Throwaway List'), confirm: find.text('Delete List'));
    // Retry the 'Delete List' tap until the 'Delete Forever' confirm zone (fm-edit-list-delete-zone, inline in the edit-list sheet) actually appears (a tap can
    // be swallowed on a loaded device), then confirm only once it is present.
    for (int attempt = 1; find.text('Delete Forever').evaluate().isEmpty; attempt++) {
      if (attempt > 3) throw TestFailure("'Delete List' never produced the 'Delete Forever' confirm zone");
      await tester.ensureVisible(find.text('Delete List'));
      await tester.tap(find.text('Delete List'));
      await tester.pumpAndSettle();
      if (find.text('Delete Forever').evaluate().isEmpty) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }
    await tester.tap(find.text('Delete Forever'));
    await tester.pumpAndSettle();
    await _waitForGone(tester, find.text('Throwaway List'));

    expect(find.text('Throwaway List'), findsNothing);
  });
}

class _FreshDirPathProvider extends PathProviderPlatform {
  _FreshDirPathProvider(this._dir);
  final Directory _dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => _dir.path;

  @override
  Future<String?> getTemporaryPath() async => _dir.path;
}
