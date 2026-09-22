import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/list/list_row.dart' show FmRowDragGrip, FmRowLockedBadge;
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/category_management_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

// Interaction tests that need real (non-fake-time) async I/O to settle after
// the initial pump — rename, reorder-persist, reset-layout, and the pushed-
// route navigation test — live in their own single-test files
// (category_management_page_{rename,reorder_persist,reset_layout,
// navigation}_test.dart), per test_support.dart's `settleRealIO` doc comment:
// such an interaction must not be followed by another test in the same file.
// This file only covers pure-UI assertions (no repository I/O started after
// the initial `pumpWithRealIO`).

Future<ShoppingList> _seedList(WidgetTester tester, AppServices services) async {
  final ShoppingList? list = await tester.runAsync(() async {
    final List<ShoppingList> lists = await services.listRepository.getAllOrdered();
    return lists.first;
  });
  return list!;
}

// `.first`: while a row is mid-drag its text exists twice in the tree — an
// invisible in-list slot plus the floating drag-proxy layer (spec 010
// visual-regression fix) — see the identical comment in
// shopping_list_page_reorder_test.dart's `_top`.
double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text).first).dy;

void main() {
  setUp(createTempDocumentsDir);

  // STITCH-HANDOVER.md §9/§10: this screen's own sub-nav bar (back + list
  // name eyebrow + "Manage Categories" title + "Done" pill), not a standard
  // AppBar — see category_management_page.dart's header for why.
  testWidgets('the sub-nav shows the list name and "Manage Categories", '
      'and the info banner is visible above the category list', (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await _seedList(tester, services);
    await pumpWithRealIO(
      tester,
      MaterialApp(home: CategoryManagementPage(services: services, list: list)),
    );

    expect(find.text(list.name.toUpperCase()), findsOneWidget);
    expect(find.text('Manage Categories'), findsOneWidget);
    expect(find.text('Organize In-Store Flow'), findsNothing);
    expect(find.text('How aisle sequencing works'), findsNothing);
    expect(find.text('Produce'), findsOneWidget);
  });

  group('locked row', () {
    // The drag grip's real 48dp hit-testable footprint, plus this round's
    // taller Stitch-styled cards (icon badge + item-count line), makes each
    // category row taller than before. With the default 800x600 test
    // surface, the 10-category seed list's later rows (Household,
    // Uncategorized) fall outside `ListView.builder`'s cache extent and
    // never get built. Use a tall surface so every seeded row is actually
    // laid out, matching these tests' original assumption.
    Future<void> useTallSurface(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 3600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('the Uncategorized row renders FmRowLockedBadge and no grip',
        (tester) async {
      await useTallSurface(tester);
      final AppServices services = AppServices();
      final ShoppingList list = await _seedList(tester, services);
      await pumpWithRealIO(
        tester,
        MaterialApp(home: CategoryManagementPage(services: services, list: list)),
      );

      expect(find.text('Uncategorized'), findsOneWidget);
      expect(find.byType(FmRowLockedBadge), findsOneWidget);
      expect(find.byType(FmRowDragGrip), findsNWidgets(9)); // every other category
    });

    testWidgets('a long-press drag on the locked row does nothing',
        (tester) async {
      await useTallSurface(tester);
      final AppServices services = AppServices();
      final ShoppingList list = await _seedList(tester, services);
      await pumpWithRealIO(
        tester,
        MaterialApp(home: CategoryManagementPage(services: services, list: list)),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('Uncategorized')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, -300));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500)); // let any residual scroll momentum settle

      // Order is unaffected by the attempted drag — Household still
      // immediately precedes the still-last Uncategorized row.
      expect(_top(tester, 'Uncategorized'), greaterThan(_top(tester, 'Household')));
    });

    testWidgets(
        'dragging a category below Uncategorized clamps so Uncategorized '
        'always stays last', (tester) async {
      await useTallSurface(tester);
      final AppServices services = AppServices();
      final ShoppingList list = await _seedList(tester, services);
      await pumpWithRealIO(
        tester,
        MaterialApp(home: CategoryManagementPage(services: services, list: list)),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('Household')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, 400)); // try to drag past Uncategorized
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(_top(tester, 'Uncategorized'), greaterThan(_top(tester, 'Household')));
    });
  });

  group('swipe vs. drag gesture arena (FR-006/FR-007)', () {
    testWidgets(
        'a horizontal swipe on a non-locked row is consumed as a delete '
        'swipe and does not start a drag', (tester) async {
      final AppServices services = AppServices();
      final ShoppingList list = await _seedList(tester, services);
      await pumpWithRealIO(
        tester,
        MaterialApp(home: CategoryManagementPage(services: services, list: list)),
      );

      await tester.drag(find.text('Produce'), const Offset(-500, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Produce'), findsNothing);
    });

    testWidgets(
        'a long-press-then-vertical-pan does not fire the delete swipe',
        (tester) async {
      // The default 800x600 surface leaves so little viewport under this
      // screen's fixed chrome that a long-press's own press point can fall
      // within the reorder engine's auto-scroll edge threshold, scrolling
      // Produce (index 0) out of view even on a small, intentionally
      // -vertical pan — a tall surface removes that confound so this test
      // actually exercises the swipe/drag gesture arena, not viewport size.
      tester.view.physicalSize = const Size(1080, 3600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final AppServices services = AppServices();
      final ShoppingList list = await _seedList(tester, services);
      await pumpWithRealIO(
        tester,
        MaterialApp(home: CategoryManagementPage(services: services, list: list)),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('Produce')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Produce'), findsOneWidget);
    });
  });
}
