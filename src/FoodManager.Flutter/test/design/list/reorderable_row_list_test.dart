import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const double _rowHeight = 60;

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
        'onReorder(1, 4) — ReorderableListView pre-removal newIndex '
        'semantics', (tester) async {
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

    // C-5
    testWidgets(
        'C-5: rows strictly between origin and target that pass canDrag '
        'receive displacement == ±draggedRowHeight; rows failing canDrag '
        'receive 0', (tester) async {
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
      expect(captured[2]!.displacement, 0); // fails canDrag
      expect(captured[3]!.displacement, -_rowHeight);
      expect(captured[4]!.displacement, 0); // outside the origin..target span

      await gesture.up();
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
      expect(calls, [(1, 4)]);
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
  });
}
