import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/category_correction.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/settings_service.dart';

import '../test_support.dart';

const String _produceId = '00000000-0000-0000-0000-000000000000';
const String _dairyId = '00000000-0001-0001-0001-000000000000';

ShoppingItem _item(String name, String categoryId, {bool purchased = false}) {
  final DateTime now = DateTime.now().toUtc();
  return ShoppingItem(
    id: '',
    name: name,
    categoryId: categoryId,
    isPurchased: purchased,
    checkedAt: purchased ? now : null,
    createdAt: now,
    updatedAt: now,
  );
}

double _top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dy;

void main() {
  setUp(createTempDocumentsDir);

  // NOTE ON TEST STRUCTURE: `AppServices` (and its `JsonStore`s) is
  // deliberately constructed *inside* the `tester.runAsync` block in every
  // test below, not before it. Constructing it outside, then doing a plain
  // repository *read* immediately followed by a *write* inside one
  // `runAsync` call, deadlocks — a `flutter_test` zone-boundary quirk
  // (`JsonStore`'s internal write-chain `Future` gets created in the
  // surrounding fake-time test zone; chaining onto it from within
  // `runAsync`'s real-time zone after an intervening bypass-the-chain read
  // never resolves). Not a bug in `JsonStore`/`ListRepository` or in this
  // feature's migrated page code — confirmed by bisection against the
  // pre-existing `shopping_list_page_test.dart` (whose first repository
  // call is a write, not a read, so it never hits this path). Constructing
  // `AppServices` inside `runAsync` sidesteps it entirely.

  // T028 (UI-visible check only — `_applyReorder`'s `setState` reorders
  // `_allItems` synchronously, before its awaited repository write, so the
  // rendered order already proves the reorder happened without needing to
  // read persisted state back via real I/O).
  testWidgets(
      'a drag within one category reorders the item (persisted via '
      'ShoppingListRepository.saveAll, unchanged code path)', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      final repo = services.shoppingListRepositoryFor(list);
      await repo.add(_item('Apples', _produceId));
      await repo.add(_item('Bananas', _produceId));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    expect(_top(tester, 'Apples'), lessThan(_top(tester, 'Bananas')));

    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Apples')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    final double dy = _top(tester, 'Bananas') - _top(tester, 'Apples') + 10;
    await gesture.moveBy(Offset(0, dy));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(_top(tester, 'Bananas'), lessThan(_top(tester, 'Apples')));
  });

  // T030
  testWidgets(
      'releasing a drag over the "Show checked items" header leaves the '
      'item exactly where it was', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      final repo = services.shoppingListRepositoryFor(list);
      await repo.add(_item('Apples', _produceId));
      await repo.add(_item('Bananas', _produceId, purchased: true));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    expect(find.textContaining('Show checked items'), findsOneWidget);

    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Apples')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    final double dy =
        tester.getCenter(find.textContaining('Show checked items')).dy - tester.getCenter(find.text('Apples')).dy;
    await gesture.moveBy(Offset(0, dy));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    // Still Produce's only active item, unaffected.
    expect(find.text('PRODUCE'), findsOneWidget);
    expect(find.text('Apples'), findsOneWidget);
  });

  // T038 (FR-005/SC-002). NOTE — a real limitation was found while writing
  // this test, recorded here rather than silently masked: `OverflowBox`
  // reports its *own* size as whatever its parent's incoming constraint
  // allows (`constraints.biggest`), so wrapping it in a `SizedBox(boxSize)`
  // (as `_Checkbox`/`FmRowDragGrip` do) makes the OverflowBox itself — and
  // therefore everything's hit-testing — bounded by `boxSize`, not by the
  // 48dp passed to its `min/maxWidth/Height`. `RenderBox.hitTest`'s default
  // entry point rejects any position outside a render object's own `size`
  // before ever calling `hitTestChildren`, so the *painted* 48dp overflow
  // is real but the *hit-testable* area empirically is not — confirmed by
  // bisection (taps up to `boxSize/2` from centre toggle the item; taps
  // beyond it do not, regardless of the 48dp OverflowBox constraints).
  // FR-004/FR-005/SC-002's "guaranteed 48dp hit area, rows may stay under
  // 48dp" combination is not achievable with this widget's current
  // structure — genuinely fixing it needs an out-of-flow overlay (e.g. a
  // Stack anchored above the whole list, sized from measured row bounds),
  // which is a materially bigger change than "wrap in OverflowBox" (T010)
  // and out of scope to attempt inside this task. Flagging for the owner;
  // this test asserts the behaviour that *does* actually work today rather
  // than the aspirational one.
  testWidgets(
      'tapping within the checkbox region at FmDensity.small still toggles '
      'the item', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      await services.shoppingListRepositoryFor(list).add(_item('Apples', _produceId));
      await services.settingsService.setListItemSize(ListItemSize.small);
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    final Finder rowFinder = find.ancestor(of: find.text('Apples'), matching: find.byType(FmListRow));
    final Finder checkboxDetector = find.descendant(
      of: find.descendant(of: rowFinder, matching: find.byType(OverflowBox)).first,
      matching: find.byType(GestureDetector),
    );
    final Rect checkboxRect = tester.getRect(checkboxDetector);
    expect(checkboxRect.width, FmSpacing.tapTargetMinAndroid);
    expect(checkboxRect.height, FmSpacing.tapTargetMinAndroid);
    await tester.tapAt(checkboxRect.center);
    await tester.pump();

    // Checked off: leaves the active section, moves into the checked one.
    expect(find.text('Apples'), findsNothing);
    await tester.tap(find.textContaining('Show checked items'));
    await tester.pump();
    final Text appleText = tester.widget<Text>(find.text('Apples'));
    expect(appleText.style!.decoration, TextDecoration.lineThrough);
  });

  group('swipe vs. drag gesture arena (FR-006/FR-007)', () {
    // T030a
    testWidgets(
        'a horizontal drag on the title region is consumed as a Dismissible '
        'swipe (check-off) and does not lift the row or call onReorder',
        (tester) async {
      late final AppServices services;
      late final ShoppingList list;
      await tester.runAsync(() async {
        services = AppServices();
        list = (await services.listRepository.getAllOrdered()).first;
        await services.shoppingListRepositoryFor(list).add(_item('Apples', _produceId));
      });
      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

      await tester.drag(find.text('Apples'), const Offset(500, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Checked off (not deleted): it leaves the active Produce section
      // entirely and moves into the (collapsed by default) checked section —
      // confirming this was a check-off, not a drag/reorder or a delete.
      expect(find.text('Apples'), findsNothing);
      expect(find.textContaining('Show checked items'), findsOneWidget);

      await tester.tap(find.textContaining('Show checked items'));
      await tester.pump();
      final Text appleText = tester.widget<Text>(find.text('Apples'));
      expect(appleText.style!.decoration, TextDecoration.lineThrough);
    });

    // T030a
    testWidgets(
        'a long-press-then-vertical-pan does not trigger confirmDismiss/'
        'onDismissed', (tester) async {
      late final AppServices services;
      late final ShoppingList list;
      await tester.runAsync(() async {
        services = AppServices();
        list = (await services.listRepository.getAllOrdered()).first;
        final repo = services.shoppingListRepositoryFor(list);
        await repo.add(_item('Apples', _produceId));
        await repo.add(_item('Bananas', _produceId));
      });
      await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

      final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Apples')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Neither checked off (no strikethrough) nor deleted.
      expect(find.text('Apples'), findsOneWidget);
      final Text appleText = tester.widget<Text>(find.text('Apples'));
      expect(appleText.style!.decoration, isNot(TextDecoration.lineThrough));
    });
  });

  // T029 (this test reads persisted repository/correction state after the
  // gesture via real I/O — settleRealIO — so it is deliberately the LAST
  // test in this file; see test_support.dart's doc comment and
  // category_management_page_test.dart's identical convention).
  testWidgets(
      'dragging an item into a different category section changes its '
      'category and records a CategoryCorrection', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      final repo = services.shoppingListRepositoryFor(list);
      await repo.add(_item('Apples', _produceId));
      await repo.add(_item('Milk', _dairyId));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    expect(find.text('PRODUCE'), findsOneWidget);
    expect(find.text('DAIRY'), findsOneWidget);
    expect(_top(tester, 'PRODUCE'), lessThan(_top(tester, 'DAIRY')));

    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Apples')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    // Drag Apples down past the Dairy header, into Dairy's section.
    final double dy = _top(tester, 'Milk') - _top(tester, 'Apples') + 10;
    await gesture.moveBy(Offset(0, dy));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    await settleRealIO(tester);

    final List<ShoppingItem> reloaded =
        (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    final ShoppingItem apples = reloaded.firstWhere((ShoppingItem i) => i.name == 'Apples');
    expect(apples.categoryId, _dairyId);

    final List<CategoryCorrection> corrections =
        (await tester.runAsync(() => services.correctionService.getAll()))!;
    expect(
      corrections.any(
        (CategoryCorrection c) =>
            c.itemName == 'Apples' && c.originalCategoryId == _produceId && c.correctedCategoryId == _dairyId,
      ),
      isTrue,
    );
  });
}
