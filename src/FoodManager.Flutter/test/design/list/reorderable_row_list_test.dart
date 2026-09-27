import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const double _rowHeight = 60;

Widget _wrap(Widget child) {
  return Directionality(textDirection: TextDirection.ltr, child: child);
}

/// Mounts [FmReorderableRowList] over [itemCount] fixed-height labelled
/// rows (`row-<index>`, `heights[index]` tall, default [_rowHeight]).
/// [onReorder] records every emitted call. [captured] (if supplied) is
/// populated with the latest [FmRowDrag] handed to each row index on every
/// build, so a test can inspect displacement/lifted mid-drag.
Widget _harness({
  required int itemCount,
  required void Function(int oldIndex, int newIndex) onReorder,
  bool Function(int)? canDrag,
  bool Function(int)? canDropAt,
  ValueChanged<int>? onDragStarted,
  List<double>? heights,
  Map<int, FmRowDrag>? captured,
  Key? listKey,
}) {
  return MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 800,
        height: 400,
        child: FmReorderableRowList(
          key: listKey,
          itemCount: itemCount,
          canDrag: canDrag,
          canDropAt: canDropAt,
          onDragStarted: onDragStarted,
          onReorder: onReorder,
          itemBuilder: (BuildContext context, int index, FmRowDrag drag) {
            captured?[index] = drag;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPressStart: drag.onDragStart,
              onLongPressMoveUpdate: drag.onDragUpdate,
              onLongPressEnd: drag.onDragEnd,
              onLongPressCancel: drag.onDragCancel,
              child: SizedBox(
                height: heights != null ? heights[index] : _rowHeight,
                width: double.infinity,
                child: Center(child: Text('row-$index')),
              ),
            );
          },
        ),
      ),
    ),
  );
}

void main() {
  group('FmReorderableRowList', () {
    // C-1: the contract-pinning test. Both pages' existing `_handleReorder`
    // depend on this exact index convention — see contracts/
    // list-row-components.md.
    testWidgets(
        'C-1: a completed drag from index 1 down past index 3 emits '
        'onReorder(1, 3) — the post-removal insertion index the pages\' '
        '_handleReorder methods expect (found during review round 2: the '
        'original (1, 4) here encoded a swapped-ternary bug — see the fix '
        'in reorderable_row_list.dart\'s _onDragEnd and the worked '
        'derivation in that comment)', (tester) async {
      final List<(int, int)> calls = [];
      await tester.pumpWidget(
        _harness(itemCount: 6, onReorder: (o, n) => calls.add((o, n))),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-1')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      // row-1's center is at y=90; land inside row-3's band (180-240).
      await gesture.moveBy(const Offset(0, 110));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(calls, [(1, 3)]);
    });

    // Investigated for spec 010 review round 1, Finding 1: the review
    // hypothesized that the lifted origin row's own RenderBox is translated
    // every frame to track the pointer (via `translateY == liftDy` on
    // `FmListRow`'s `AnimatedContainer.transform`), so `_resolveTarget`'s
    // ascending scan would hit the origin's own self-tracking bounds before
    // reaching a real row further down, permanently pinning the target at
    // the origin on downward drags.
    //
    // This does NOT reproduce. Verified directly (temporary `print`
    // instrumentation in `_resolveTarget`, since removed) against the real
    // `FmListRow`/`Dismissible` production wrapping: a lifted row's
    // `RenderBox.localToGlobal(Offset.zero)` stays fixed at its original
    // layout slot for the whole drag and never reflects `liftDy`. This is a
    // structural guarantee of Flutter's render tree, not an accident of
    // this code: `RenderObject.getTransformTo`/`localToGlobal` composes
    // only *ancestor* `applyPaintTransform` calls on the path from a box up
    // to the root — a `Transform`'s own matrix is applied to how its
    // children are positioned/painted, never to the `Transform` render
    // object's own reported frame within its parent. Since `AnimatedContainer`
    // (and, in production, `Dismissible`) is itself the render object bound
    // to each row's `GlobalKey`, its own `transform` can never move its own
    // `localToGlobal` result — so there is no self-tracking box to collide
    // with. This test (using a dedicated harness that applies
    // `Transform.translate(liftDy)` to the lifted row, matching production)
    // passes unmodified: drag several small per-frame moves downward past
    // multiple rows and confirm the target still advances past the origin.
    // Kept as a regression/coverage addition — the existing suite's shared
    // `_harness` never wires any transform for the lifted row at all, so it
    // couldn't have caught a real version of this bug either way.
    testWidgets(
        'downward drag driven by many small per-frame updates resolves '
        'past the origin row, not stuck at it', (tester) async {
      final List<(int, int)> calls = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 400,
              child: FmReorderableRowList(
                itemCount: 8,
                onReorder: (o, n) => calls.add((o, n)),
                itemBuilder: (BuildContext context, int index, FmRowDrag drag) {
                  final double translateY = drag.lifted ? drag.liftDy : 0;
                  return Transform.translate(
                    offset: Offset(0, translateY),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onLongPressStart: drag.onDragStart,
                      onLongPressMoveUpdate: drag.onDragUpdate,
                      onLongPressEnd: drag.onDragEnd,
                      onLongPressCancel: drag.onDragCancel,
                      child: SizedBox(
                        height: _rowHeight,
                        width: double.infinity,
                        child: Center(child: Text('row-$index')),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-1')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      // row-1 center is at y=90. 10 small moves of 15px each (150px total)
      // land the pointer at y=240, inside row-4's band [240, 300) —
      // three rows past the origin.
      for (int i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, 15));
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();

      expect(calls, [(1, 4)]);
    });

    // C-4
    testWidgets('C-4: release at the origin index emits no onReorder',
        (tester) async {
      final List<(int, int)> calls = [];
      await tester.pumpWidget(
        _harness(itemCount: 4, onReorder: (o, n) => calls.add((o, n))),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-1')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.up();
      await tester.pump();

      expect(calls, isEmpty);
    });

    // C-11
    testWidgets('C-11: onDragStarted fires once with the origin index',
        (tester) async {
      final List<int> starts = [];
      await tester.pumpWidget(
        _harness(
          itemCount: 4,
          onReorder: (_, __) {},
          onDragStarted: starts.add,
        ),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-2')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.up();
      await tester.pump();

      expect(starts, [2]);
    });

    // C-2
    testWidgets(
        'C-2: canDrag(index) == false means long-press on that row starts '
        'nothing and its builder receives FmRowDrag.disabled', (tester) async {
      final List<int> starts = [];
      final Map<int, FmRowDrag> captured = {};
      await tester.pumpWidget(
        _harness(
          itemCount: 4,
          onReorder: (_, __) {},
          canDrag: (i) => i != 0,
          onDragStarted: starts.add,
          captured: captured,
        ),
      );

      expect(captured[0]!.onDragStart, isNull);
      expect(captured[0]!.onDragUpdate, isNull);
      expect(captured[0]!.onDragEnd, isNull);
      expect(captured[0]!.lifted, isFalse);
      expect(captured[0]!.displacement, 0);

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-0')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.up();
      await tester.pump();

      expect(starts, isEmpty);
    });

    // C-3
    testWidgets(
        'C-3: release over a row where canDropAt is false emits no '
        'onReorder and the row returns home', (tester) async {
      final List<(int, int)> calls = [];
      await tester.pumpWidget(
        _harness(
          itemCount: 5,
          onReorder: (o, n) => calls.add((o, n)),
          canDropAt: (i) => i != 2,
        ),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-1')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      // Land inside row-2's band (120-180): a non-droppable target.
      await gesture.moveBy(const Offset(0, 50));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(calls, isEmpty);
    });

    // C-5 (revised for the header-displacement fix: a row that fails
    // `canDrag` — e.g. a category header, represented here by index 2 —
    // still receives the same real displacement as a draggable row at the
    // same position within the origin..target span. `canDrag` only ever
    // gates whether a row can itself START a drag (see the C-2 test above,
    // and `_dragFor`'s onDragStart/onDragUpdate/onDragEnd/onDragCancel,
    // still null for index 2 below) — it must NOT gate displacement, or
    // headers freeze in place mid-drag while items around them slide,
    // producing a blank gap and paint-order occlusion. See
    // reorderable_row_list.dart's `_dragFor` comment for the full bug
    // report this fixes.
    testWidgets(
        'C-5: rows strictly between origin and target receive displacement '
        '== ±draggedRowHeight regardless of canDrag — a non-draggable '
        '"header" row (index 2) gets the identical value a draggable row '
        'at the same position would, while still never itself starting a '
        'drag', (tester) async {
      final Map<int, FmRowDrag> captured = {};
      await tester.pumpWidget(
        _harness(
          itemCount: 5,
          onReorder: (_, __) {},
          canDrag: (i) => i != 2,
          captured: captured,
        ),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-0')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      // Drag from 0 down into row-3's band (180-240): target = 3.
      await gesture.moveBy(const Offset(0, 200));
      await tester.pump();

      expect(captured[1]!.displacement, -_rowHeight);
      // Index 2 fails canDrag (our "header") but sits inside the
      // origin..target span exactly like index 1/3 — same magnitude/sign.
      expect(captured[2]!.displacement, -_rowHeight);
      expect(captured[2]!.reorderActive, isTrue);
      // It still can never start its own drag.
      expect(captured[2]!.onDragStart, isNull);
      expect(captured[2]!.onDragUpdate, isNull);
      expect(captured[2]!.onDragEnd, isNull);
      expect(captured[3]!.displacement, -_rowHeight);
      expect(captured[4]!.displacement, 0); // outside the origin..target span
      expect(captured[4]!.reorderActive, isTrue); // still tags along, no-op

      await gesture.up();
      await tester.pump();
    });

    // FmRowDisplacement: the other half of the header-displacement fix.
    // `_dragFor` now hands every row a correct displacement regardless of
    // `canDrag`, but a row still has to consume that value to actually move
    // — `FmRowDisplacement` is what non-`FmListRow` rows (category headers,
    // section notices, the footer spacer) wrap themselves in to do that,
    // and it must use the exact same `FmMotion.displace`/`displaceCurve`
    // constants `FmListRow`'s own `AnimatedContainer` uses, not a
    // second/invented timing.
    group('FmRowDisplacement', () {
      testWidgets(
          'idle (reorderActive: false) renders no translation and '
          'Duration.zero, regardless of a stale displacement value',
          (tester) async {
        await tester.pumpWidget(
          _wrap(
            const FmRowDisplacement(
              drag: FmRowDrag(displacement: -60),
              child: SizedBox(height: 40, child: Text('header')),
            ),
          ),
        );

        final AnimatedContainer animated = tester.widget<AnimatedContainer>(
          find.byType(AnimatedContainer),
        );
        expect(animated.duration, Duration.zero);
        expect(animated.transform!.getTranslation().y, 0);
      });

      testWidgets(
          'reorderActive translates by displacement using FmMotion.displace '
          '/ displaceCurve — the identical constants FmListRow uses for its '
          'own displaced-sibling animation', (tester) async {
        await tester.pumpWidget(
          _wrap(
            const FmRowDisplacement(
              drag: FmRowDrag(reorderActive: true, displacement: -70),
              child: SizedBox(height: 40, child: Text('header')),
            ),
          ),
        );

        final AnimatedContainer animated = tester.widget<AnimatedContainer>(
          find.byType(AnimatedContainer),
        );
        // Same constants asserted against in list_row_test.dart's L-9 test
        // ('a displaced sibling ... translates by displacement using the
        // 200ms displace transition') for FmListRow's own AnimatedContainer
        // — the two row kinds must never drift onto separate timings.
        expect(animated.duration, FmMotion.displace);
        expect(animated.curve, FmMotion.displaceCurve);
        expect(animated.transform!.getTranslation().y, closeTo(-70, 0.001));
      });
    });

    // Review round 3: an upward drag's displacement preview and its final
    // onReorder value must agree on the same "insert after target"
    // convention the downward branch already uses — a prior version shifted
    // `target` itself (opening the visual gap BEFORE target) while
    // `_onDragEnd` computed "insert after target," landing the dragged row
    // one slot further than the gap the user was shown. No existing test
    // drove an upward drag through both checks together.
    testWidgets(
        'upward drag: displacement preview and final onReorder agree on '
        '"insert after target"', (tester) async {
      final List<(int, int)> calls = [];
      final Map<int, FmRowDrag> captured = {};
      await tester.pumpWidget(
        _harness(
          itemCount: 5,
          onReorder: (o, n) => calls.add((o, n)),
          captured: captured,
        ),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-3')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      // Drag row-3 up into row-1's band (60-120): target = 1.
      await gesture.moveBy(const Offset(0, -150));
      await tester.pump();

      // The visual gap opens strictly after row-1 (row-1 itself is
      // untouched; only row-2 shifts down to vacate the slot right below
      // it), matching "drop lands right after the target row."
      expect(captured[0]!.displacement, 0);
      expect(captured[1]!.displacement, 0); // target itself: not displaced
      expect(captured[2]!.displacement, _rowHeight);

      await gesture.up();
      await tester.pump();

      // The drop must land in that same gap: after row-1, i.e. newIndex=2
      // on the post-removal list — not one slot further.
      expect(calls, [(3, 2)]);
      await tester.pump();
    });

    // C-10
    testWidgets(
        'C-10: drop resolution uses real geometry, not a uniform row '
        'height, across mixed-height rows', (tester) async {
      final List<(int, int)> calls = [];
      // row-0: 100 tall "header"; rows 1-4: 40 tall items.
      final heights = [100.0, 40.0, 40.0, 40.0, 40.0];
      await tester.pumpWidget(
        _harness(
          itemCount: 5,
          onReorder: (o, n) => calls.add((o, n)),
          heights: heights,
        ),
      );

      // row-3 spans [100+40*2, 100+40*3) = [180, 220).
      // row-1 center is at y = 100 + 20 = 120.
      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-1')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, 80)); // 120 + 80 = 200 -> row-3
      await tester.pump();
      await gesture.up();
      await tester.pump();

      // Uniform-rowH math (origin + dy/rowH) would target a different row
      // than the header-skewed real geometry does.
      expect(calls, [(1, 3)]);
    });

    // C-8
    testWidgets(
        'C-8: didChangeMetrics mid-drag cancels the drag: no onReorder, no '
        'exception', (tester) async {
      final List<(int, int)> calls = [];
      await tester.pumpWidget(
        _harness(itemCount: 4, onReorder: (o, n) => calls.add((o, n))),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-1')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();

      tester.binding.handleMetricsChanged();
      await tester.pump();

      await gesture.up();
      await tester.pump();

      expect(calls, isEmpty);
      expect(tester.takeException(), isNull);
    });

    // C-9
    testWidgets(
        'C-9: disposing the widget mid-drag tears down cleanly, no '
        'exception, no leaked ticker', (tester) async {
      await tester.pumpWidget(
        _harness(itemCount: 4, onReorder: (_, __) {}),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-1')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      await gesture.up();
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    // Visual-regression fix: the lifted row must genuinely float above
    // rows it passes over, painted in its own layer on top of the
    // `ListView` rather than translated in-place (where paint order, not
    // elevation, decides who's on top). See reorderable_row_list.dart's
    // `_buildFloatingProxy`/`FmFloatingDragProxy` and this file's header.
    group('floating drag proxy (visual-regression fix)', () {
      testWidgets(
          'while dragging, the lifted row\'s in-list slot renders with '
          'Opacity 0, and a separate FmFloatingDragProxy exists in the '
          'tree — sibling rows are unaffected', (tester) async {
        await tester.pumpWidget(
          _harness(itemCount: 4, onReorder: (_, __) {}),
        );

        final TestGesture gesture =
            await tester.startGesture(tester.getCenter(find.text('row-1')));
        await tester.pump(kLongPressTimeout + kPressTimeout);
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump();

        // Exactly one floating proxy exists while dragging.
        expect(find.byType(FmFloatingDragProxy), findsOneWidget);

        // The dragged row's text now exists twice: once (invisible) in its
        // original ListView slot, once inside the floating proxy.
        expect(find.text('row-1'), findsNWidgets(2));

        // The copy inside the floating proxy is fully opaque.
        final Finder proxyRow1 = find.descendant(
          of: find.byType(FmFloatingDragProxy),
          matching: find.text('row-1'),
        );
        expect(proxyRow1, findsOneWidget);

        // The other (in-list) copy of 'row-1' — found within the
        // `ListView`, not the floating proxy — is wrapped in an Opacity of
        // 0, scoped to that row alone — sibling rows keep full opacity.
        final Finder inListRow1 = find.descendant(
          of: find.byType(ListView),
          matching: find.text('row-1'),
        );
        expect(inListRow1, findsOneWidget);
        final Opacity inListOpacity = tester.widget<Opacity>(
          find.ancestor(
            of: inListRow1,
            matching: find.byType(Opacity),
          ).first,
        );
        expect(inListOpacity.opacity, 0);

        // A sibling row (row-2) is never wrapped in an Opacity of 0.
        final Iterable<Opacity> row2Opacities = tester
            .widgetList<Opacity>(
              find.ancestor(
                of: find.text('row-2'),
                matching: find.byType(Opacity),
              ),
            )
            .where((Opacity o) => o.opacity == 0);
        expect(row2Opacities, isEmpty);

        await gesture.up();
        await tester.pump();
      });

      testWidgets(
          'a Positioned ancestor of the floating proxy tracks the origin '
          'row\'s live position as the drag moves', (tester) async {
        await tester.pumpWidget(
          _harness(itemCount: 4, onReorder: (_, __) {}),
        );

        final TestGesture gesture =
            await tester.startGesture(tester.getCenter(find.text('row-1')));
        await tester.pump(kLongPressTimeout + kPressTimeout);
        await tester.pump();

        Positioned positionedFor(Finder proxyFinder) => tester.widget<Positioned>(
              find.ancestor(
                of: proxyFinder,
                matching: find.byType(Positioned),
              ).first,
            );

        final Finder proxy = find.byType(FmFloatingDragProxy);
        final double topBeforeMove = positionedFor(proxy).top!;

        await gesture.moveBy(const Offset(0, 40));
        await tester.pump();

        final double topAfterMove = positionedFor(proxy).top!;
        expect(topAfterMove, closeTo(topBeforeMove + 40, 0.5));

        await gesture.up();
        await tester.pump();
      });

      testWidgets(
          'after the drag ends, the floating proxy is gone and the '
          'original row is fully opaque again', (tester) async {
        await tester.pumpWidget(
          _harness(itemCount: 4, onReorder: (_, __) {}),
        );

        final TestGesture gesture =
            await tester.startGesture(tester.getCenter(find.text('row-1')));
        await tester.pump(kLongPressTimeout + kPressTimeout);
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump();

        expect(find.byType(FmFloatingDragProxy), findsOneWidget);

        await gesture.up();
        await tester.pump();

        expect(find.byType(FmFloatingDragProxy), findsNothing);
        expect(find.text('row-1'), findsOneWidget);
        final Iterable<Opacity> zeroOpacities = tester
            .widgetList<Opacity>(
              find.ancestor(
                of: find.text('row-1'),
                matching: find.byType(Opacity),
              ),
            )
            .where((Opacity o) => o.opacity == 0);
        expect(zeroOpacities, isEmpty);
      });
    });

    // C-6 / C-7: auto-scroll near the viewport edge.
    testWidgets(
        'C-6/C-7: dragging within the bottom edge band scrolls the list '
        'toward maxScrollExtent, then stops there; leaving the edge band '
        'stops it too', (tester) async {
      // 20 rows * 60 = 1200, viewport is 400 tall (see _harness) -> scrolls.
      await tester.pumpWidget(
        _harness(itemCount: 20, onReorder: (_, __) {}),
      );

      final ScrollableState scrollable =
          tester.state<ScrollableState>(find.byType(Scrollable));

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-0')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      // Move to within FmDrag.autoScrollEdge (56dp) of the 400px-tall
      // viewport's bottom edge.
      await gesture.moveTo(const Offset(400, 390));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final double afterEdge = scrollable.position.pixels;
      expect(afterEdge, greaterThan(0));

      // Pumping further keeps advancing until maxScrollExtent, then stops.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      final double atMax = scrollable.position.pixels;
      expect(atMax, scrollable.position.maxScrollExtent);

      // Move away from the edge band: no further scrolling (already
      // maxed, but also verifies the ticker actually stops rather than
      // erroring past the clamp).
      await gesture.moveTo(const Offset(400, 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(scrollable.position.pixels, atMax);

      await gesture.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    // Bug #1 (2026-09-26 device QA pass): SingleTickerProviderStateMixin
    // only ever tolerates ONE createTicker() call for the lifetime of the
    // State object — even after the first ticker is fully stopped and
    // disposed, a second createTicker() throws "multiple tickers were
    // created". _startAutoScroll's own re-entrancy guard doesn't help here:
    // it only prevents creating a second ticker *while one is still live*,
    // but re-entering the auto-scroll edge band after having left it once
    // (dispose -> null out -> createTicker again) still calls createTicker()
    // a second time on the same widget State.
    testWidgets(
        'auto-scroll can restart within the same drag after leaving the '
        'edge band once, with no "multiple tickers" FlutterError',
        (tester) async {
      await tester.pumpWidget(
        _harness(itemCount: 20, onReorder: (_, __) {}),
      );

      final TestGesture gesture =
          await tester.startGesture(tester.getCenter(find.text('row-0')));
      await tester.pump(kLongPressTimeout + kPressTimeout);

      // Enter the bottom edge band: starts the auto-scroll ticker.
      await gesture.moveTo(const Offset(400, 390));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Leave the edge band: stops and disposes the ticker.
      await gesture.moveTo(const Offset(400, 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Re-enter the edge band within the same drag: must create a new
      // ticker on the same State object without throwing.
      await gesture.moveTo(const Offset(400, 390));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await gesture.up();
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'auto-scroll can restart across two separate drag sessions on the '
        'same mounted list, with no "multiple tickers" FlutterError',
        (tester) async {
      await tester.pumpWidget(
        _harness(itemCount: 20, onReorder: (_, __) {}),
      );

      Future<void> dragIntoEdgeBandAndRelease() async {
        final TestGesture gesture =
            await tester.startGesture(tester.getCenter(find.text('row-0')));
        await tester.pump(kLongPressTimeout + kPressTimeout);
        await gesture.moveTo(const Offset(400, 390));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.up();
        await tester.pump();
      }

      await dragIntoEdgeBandAndRelease();
      await dragIntoEdgeBandAndRelease();

      expect(tester.takeException(), isNull);
    });
  });
}
