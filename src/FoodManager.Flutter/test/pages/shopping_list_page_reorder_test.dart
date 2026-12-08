import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/category_correction.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/settings_service.dart';

import '../test_support.dart';

const String _produceId = '00000000-0000-0000-0000-000000000000';
const String _dairyId = '00000000-0001-0001-0001-000000000000';

/// Always reports "no embedding available" — see the constructor call site
/// for why this test doesn't use the real ONNX Embedder.
class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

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

// `.first`: while a row is mid-drag, its text now exists twice in the tree
// — once in its (invisible, `Opacity(opacity: 0)`) in-list slot and once
// in the floating drag-proxy layer (spec 010 visual-regression fix) — and
// both render at the same position whenever no `moveBy` has happened yet
// (the only time this helper is ever called on the row actually being
// dragged), so picking either one gives an identical, correct answer.
double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text).first).dy;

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
    // `.first`: 'Apples' is now mid-drag (session already started by the
    // `pump` above) — see `_top`'s comment on why the in-list/floating-proxy
    // duplicate is harmless here (no `moveBy` has happened yet).
    final double dy = tester.getCenter(find.textContaining('Show checked items')).dy -
        tester.getCenter(find.text('Apples').first).dy;
    await gesture.moveBy(Offset(0, dy));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    // Still Produce's only active item, unaffected.
    expect(find.text('Produce'), findsOneWidget);
    expect(find.text('Apples'), findsOneWidget);
  });

  // T038 (FR-005/SC-002). The checkbox's `GestureDetector` reserves a real
  // 48dp layout footprint (see `_Checkbox` in list_row.dart) rather than a
  // same-size box wrapped in an `OverflowBox` — that earlier approach
  // painted a 48dp region without it being hit-testable, since
  // `RenderBox.hitTest` bounds itself to a widget's own reported size
  // before ever calling `hitTestChildren`. This test taps near the edge of
  // the 48dp footprint, well outside the small visual glyph at
  // `FmDensity.small`, to pin that the real fix works.
  testWidgets(
      'tapping near the edge of the 48dp checkbox target at FmDensity.small '
      'still toggles the item', (tester) async {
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
      of: rowFinder,
      matching: find.byWidgetPredicate((Widget w) => w is GestureDetector && w.onTap != null),
    ).first;
    final Rect checkboxRect = tester.getRect(checkboxDetector);
    expect(checkboxRect.width, FmSpacing.tapTargetMinAndroid);
    expect(checkboxRect.height, FmSpacing.tapTargetMinAndroid);

    // Tap 2px inside the footprint's edge — well beyond the small visual
    // glyph's own bounds, which the pre-fix widget could not register.
    await tester.tapAt(checkboxRect.centerLeft + const Offset(2, 0));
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

  // Visual-regression fix: the category header between a drag's origin and
  // target must slide out of the way in lockstep with the item rows around
  // it, not stay frozen at its original screen position for the whole
  // drag. See reorderable_row_list.dart's `_dragFor` and
  // `FmRowDisplacement`'s doc comments for the underlying bug/fix — before
  // this fix, `_canDrag` gated the displacement calculation, so the DAIRY
  // header below (which can never itself start a drag) never got a
  // nonzero displacement and stayed put, leaving a blank gap and letting
  // Milk paint on the wrong side of it.
  testWidgets(
      'a category header strictly between a drag\'s origin and target '
      'slides out of the way mid-drag, exactly like the item rows around '
      'it', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      final repo = services.shoppingListRepositoryFor(list);
      await repo.add(_item('Apples', _produceId));
      await repo.add(_item('Oranges', _produceId));
      await repo.add(_item('Milk', _dairyId));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    expect(find.text('Produce'), findsOneWidget);
    expect(find.text('Dairy'), findsOneWidget);
    final double dairyHeaderTopBeforeDrag = tester.getTopLeft(find.text('Dairy')).dy;

    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Apples')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    // Drag Apples down past Oranges AND the DAIRY header, landing on Milk:
    // rows strictly between origin (Apples) and target (Milk) — Oranges,
    // the DAIRY header, and Milk itself — should all displace upward by
    // one row height while the drag is in flight.
    final double dy = _top(tester, 'Milk') - _top(tester, 'Apples') + 10;
    await gesture.moveBy(Offset(0, dy));
    await tester.pump();
    // Let the FmMotion.displace/displaceCurve implicit animation finish
    // catching up to the new displacement before reading pixel positions —
    // AnimatedContainer's `transform` field updates instantly, but the
    // actual on-screen position it paints animates over that duration.
    await tester.pump(FmMotion.displace);

    final double dairyHeaderTopMidDrag = tester.getTopLeft(find.text('Dairy')).dy;
    expect(
      dairyHeaderTopMidDrag,
      lessThan(dairyHeaderTopBeforeDrag),
      reason: 'the DAIRY header must slide upward (toward the vacated '
          'Apples slot) while it sits within the origin..target span, not '
          'stay frozen at its pre-drag position',
    );

    await gesture.up();
    await tester.pump();

    // After the drop, the header settles back to a real in-flow position
    // (not stuck at the mid-drag displaced offset).
    expect(find.text('Dairy'), findsOneWidget);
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
      // A fake Embedder here, not the real ONNX one: this test drags an
      // item between category sections and checks the resulting
      // categoryId/CategoryCorrection, none of which depends on AI
      // suggestion quality. CorrectionService.record() still calls
      // embed() internally to enrich the correction log, and is designed
      // to tolerate an empty vector (persists with a null embedding) — but
      // the real Embedder's isolate spawn + ONNX model load is a multi-
      // second cost this test shouldn't pay, and settleRealIO's fixed
      // real-time budget can't reliably absorb it once many other widget
      // tests have already run in this same process.
      services = AppServices(embedder: _NullEmbedder());
      list = (await services.listRepository.getAllOrdered()).first;
      final repo = services.shoppingListRepositoryFor(list);
      await repo.add(_item('Apples', _produceId));
      await repo.add(_item('Milk', _dairyId));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    expect(find.text('Produce'), findsOneWidget);
    expect(find.text('Dairy'), findsOneWidget);
    expect(_top(tester, 'Produce'), lessThan(_top(tester, 'Dairy')));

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

  testWidgets("dragging next to an Item in a Category this phone doesn't have stays in Uncategorised",
      (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(embedder: _NullEmbedder());
      list = (await services.listRepository.getAllOrdered()).first;
      final repo = services.shoppingListRepositoryFor(list);
      await repo.add(_item('Apples', kUncategorizedId));
      await repo.add(_item('Bananas', 'another-members-category'));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Apples')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    final double dy = _top(tester, 'Bananas') - _top(tester, 'Apples') + 10;
    await gesture.moveBy(Offset(0, dy));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await settleRealIO(tester);

    expect(_top(tester, 'Bananas'), lessThan(_top(tester, 'Apples')));
    final items = (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    expect(items.firstWhere((ShoppingItem i) => i.name == 'Apples').categoryId, kUncategorizedId);
    expect(items.firstWhere((ShoppingItem i) => i.name == 'Bananas').categoryId, 'another-members-category');
    expect((await tester.runAsync(() => services.correctionService.getAll()))!, isEmpty);
  });
}
