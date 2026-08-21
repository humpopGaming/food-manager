import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/list/list_row.dart' show FmRowDragGrip, FmRowLockedBadge;
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/category_management_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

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

  // Spec 010 US3 (FR-001/FR-002) — see also Phase 5 T043/T044.
  testWidgets('DOUBLE-TAP TO EDIT is visible below the AppBar and above '
      'the list', (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await _seedList(tester, services);
    await pumpWithRealIO(
      tester,
      MaterialApp(home: CategoryManagementPage(services: services, list: list)),
    );

    expect(find.text('DOUBLE-TAP TO EDIT'), findsOneWidget);
    final double appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    final double hintTop = tester.getTopLeft(find.text('DOUBLE-TAP TO EDIT')).dy;
    final double hintBottom = tester.getBottomLeft(find.text('DOUBLE-TAP TO EDIT')).dy;
    expect(hintTop, greaterThanOrEqualTo(appBarBottom));
    expect(hintBottom, lessThan(_top(tester, 'PRODUCE')));
  });

  group('locked row', () {
    // The drag grip's real 48dp hit-testable footprint (fixed post-analyze,
    // see list_row.dart's `_Checkbox`/`FmRowDragGrip` header notes) makes
    // each category row taller than before. With the default 800x600 test
    // surface, the 10-category seed list's later rows (HOUSEHOLD,
    // UNCATEGORIZED) fall outside `ListView.builder`'s cache extent and
    // never get built. Use a tall surface so every seeded row is actually
    // laid out, matching these tests' original assumption.
    Future<void> useTallSurface(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('the Uncategorised row renders FmRowLockedBadge and no grip',
        (tester) async {
      await useTallSurface(tester);
      final AppServices services = AppServices();
      final ShoppingList list = await _seedList(tester, services);
      await pumpWithRealIO(
        tester,
        MaterialApp(home: CategoryManagementPage(services: services, list: list)),
      );

      expect(find.text('UNCATEGORIZED'), findsOneWidget);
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
          await tester.startGesture(tester.getCenter(find.text('UNCATEGORIZED')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, -300));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500)); // let any residual scroll momentum settle

      // Order is unaffected by the attempted drag — Household still
      // immediately precedes the still-last Uncategorised row.
      expect(_top(tester, 'UNCATEGORIZED'), greaterThan(_top(tester, 'HOUSEHOLD')));
    });

    testWidgets(
        'dragging a category below Uncategorised clamps so Uncategorised '
        'always stays last', (tester) async {
      await useTallSurface(tester);
      final AppServices services = AppServices();
      final ShoppingList list = await _seedList(tester, services);
      await pumpWithRealIO(
        tester,
        MaterialApp(home: CategoryManagementPage(services: services, list: list)),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('HOUSEHOLD')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, 400)); // try to drag past Uncategorised
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(_top(tester, 'UNCATEGORIZED'), greaterThan(_top(tester, 'HOUSEHOLD')));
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

      await tester.drag(find.text('PRODUCE'), const Offset(-500, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('PRODUCE'), findsNothing);
    });

    testWidgets(
        'a long-press-then-vertical-pan does not fire the delete swipe',
        (tester) async {
      final AppServices services = AppServices();
      final ShoppingList list = await _seedList(tester, services);
      await pumpWithRealIO(
        tester,
        MaterialApp(home: CategoryManagementPage(services: services, list: list)),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('PRODUCE')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('PRODUCE'), findsOneWidget);
    });
  });

  // T026 (this test reads persisted repository state after the gesture via
  // real I/O, so it is deliberately the LAST test in this file — see
  // test_support.dart's settleRealIO doc comment on why an interaction that
  // needs real I/O afterward should not be followed by another test in the
  // same file).
  testWidgets(
      'long-press-dragging a category reorders _categories and persists '
      'via ListRepository.setCategoryOrder', (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await _seedList(tester, services);
    await pumpWithRealIO(
      tester,
      MaterialApp(home: CategoryManagementPage(services: services, list: list)),
    );

    expect(_top(tester, 'PRODUCE'), lessThan(_top(tester, 'DAIRY')));

    final TestGesture gesture =
        await tester.startGesture(tester.getCenter(find.text('PRODUCE')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    // Drag Produce (index 0) down past Dairy (index 1).
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(_top(tester, 'DAIRY'), lessThan(_top(tester, 'PRODUCE')));

    await settleRealIO(tester);

    final ShoppingList reloaded =
        (await tester.runAsync(() => services.listRepository.getById(list.id)))!;
    final int produceIndex = reloaded.categoryOrder.indexOf('00000000-0000-0000-0000-000000000000');
    final int dairyIndex = reloaded.categoryOrder.indexOf('00000000-0001-0001-0001-000000000000');
    expect(dairyIndex, lessThan(produceIndex));
  });

  // T041 (this test uses tester.runAsync for a navigation push, which —
  // like T026's settleRealIO above — leaves the test binding unable to
  // reliably service real async I/O for whichever test runs next in this
  // file (test_support.dart's doc comment on this). Deliberately last.
  testWidgets('renders an AppBar titled "Manage Categories" with a back '
      'button that pops the route', (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await _seedList(tester, services);
    final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
    await pumpWithRealIO(
      tester,
      MaterialApp(navigatorKey: navKey, home: const Scaffold(body: Text('base'))),
    );

    await tester.runAsync(() async {
      navKey.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => CategoryManagementPage(services: services, list: list),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // push transition

    expect(find.widgetWithText(AppBar, 'Manage Categories'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.byType(CategoryManagementPage), findsNothing);
    expect(find.text('base'), findsOneWidget);
  });
}
