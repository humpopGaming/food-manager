import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: FmAppTheme.light(),
      home: Scaffold(body: Center(child: SizedBox(width: 300, height: 80, child: child))),
    );

void main() {
  group('FmHoldRadiate', () {
    testWidgets('holding still for the full duration fires onTriggered once', (tester) async {
      var fired = 0;
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        onTriggered: () => fired++,
        child: const ColoredBox(color: Colors.white),
      )));

      final TestGesture g = await tester.startGesture(tester.getCenter(find.byType(FmHoldRadiate)));
      await tester.pump(FmHoldRadiate.holdDuration - const Duration(milliseconds: 50));
      expect(fired, 0, reason: 'not before the hold completes');
      await tester.pump(const Duration(milliseconds: 100));
      expect(fired, 1);
      await g.up();
      await tester.pumpAndSettle();
      expect(fired, 1, reason: 'releasing afterwards never fires it again');
    });

    testWidgets('releasing early never fires', (tester) async {
      var fired = 0;
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        onTriggered: () => fired++,
        child: const ColoredBox(color: Colors.white),
      )));

      final TestGesture g = await tester.startGesture(tester.getCenter(find.byType(FmHoldRadiate)));
      await tester.pump(const Duration(milliseconds: 400));
      await g.up();
      await tester.pump(const Duration(seconds: 2));
      expect(fired, 0);
    });

    testWidgets('moving past the slop cancels it (the finger is dragging or scrolling)', (tester) async {
      var fired = 0;
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        onTriggered: () => fired++,
        child: const ColoredBox(color: Colors.white),
      )));

      final TestGesture g = await tester.startGesture(tester.getCenter(find.byType(FmHoldRadiate)));
      await tester.pump(const Duration(milliseconds: 300));
      await g.moveBy(Offset(FmHoldRadiate.cancelSlop + 5, 0));
      await tester.pump(FmHoldRadiate.holdDuration);
      expect(fired, 0);
      await g.up();
    });

    testWidgets('small finger jitter inside the slop does not cancel it', (tester) async {
      var fired = 0;
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        onTriggered: () => fired++,
        child: const ColoredBox(color: Colors.white),
      )));

      final TestGesture g = await tester.startGesture(tester.getCenter(find.byType(FmHoldRadiate)));
      await tester.pump(const Duration(milliseconds: 200));
      await g.moveBy(const Offset(3, 2));
      await tester.pump(FmHoldRadiate.holdDuration);
      expect(fired, 1);
      await g.up();
    });

    testWidgets('a quick tap shows no ring at all', (tester) async {
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        onTriggered: () {},
        child: const ColoredBox(color: Colors.white),
      )));

      final TestGesture g = await tester.startGesture(tester.getCenter(find.byType(FmHoldRadiate)));
      await tester.pump(FmHoldRadiate.showAfter - const Duration(milliseconds: 20));
      expect(tester.state<FmHoldRadiateState>(find.byType(FmHoldRadiate)).ring, isNull);
      await g.up();
    });

    testWidgets('the ring starts at the pressed point and keeps growing until it fires', (tester) async {
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        onTriggered: () {},
        child: const ColoredBox(color: Colors.white),
      )));
      final Rect box = tester.getRect(find.byType(FmHoldRadiate));
      final Offset pressed = box.topLeft + const Offset(40, 30);

      final TestGesture g = await tester.startGesture(pressed);
      await tester.pump(); // the animation clock starts on the first frame
      await tester.pump(FmHoldRadiate.showAfter + const Duration(milliseconds: 60));
      final FmHoldRadiateRing early = tester.state<FmHoldRadiateState>(find.byType(FmHoldRadiate)).ring!;
      expect(early.centre, pressed - box.topLeft, reason: 'radiates from where the finger is');

      await tester.pump(const Duration(milliseconds: 250));
      final FmHoldRadiateRing mid = tester.state<FmHoldRadiateState>(find.byType(FmHoldRadiate)).ring!;
      await tester.pump(const Duration(milliseconds: 250));
      final FmHoldRadiateRing late = tester.state<FmHoldRadiateState>(find.byType(FmHoldRadiate)).ring!;

      expect(mid.radius, greaterThan(early.radius));
      expect(late.radius, greaterThan(mid.radius));
      expect(mid.centre, early.centre);
      await g.up();
      await tester.pumpAndSettle();
    });

    testWidgets('the ring fades away after release and is gone', (tester) async {
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        onTriggered: () {},
        child: const ColoredBox(color: Colors.white),
      )));
      final TestGesture g = await tester.startGesture(tester.getCenter(find.byType(FmHoldRadiate)));
      await tester.pump(const Duration(milliseconds: 400));
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.state<FmHoldRadiateState>(find.byType(FmHoldRadiate)).ring, isNull);
    });

    testWidgets('shouldStart can veto a press (e.g. over the checkbox)', (tester) async {
      var fired = 0;
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        shouldStart: (Offset local) => local.dx > 100,
        onTriggered: () => fired++,
        child: const ColoredBox(color: Colors.white),
      )));
      final Rect box = tester.getRect(find.byType(FmHoldRadiate));

      final TestGesture vetoed = await tester.startGesture(box.topLeft + const Offset(20, 40));
      await tester.pump(FmHoldRadiate.holdDuration + const Duration(milliseconds: 50));
      await vetoed.up();
      expect(fired, 0);

      final TestGesture allowed = await tester.startGesture(box.topLeft + const Offset(200, 40));
      await tester.pump(FmHoldRadiate.holdDuration + const Duration(milliseconds: 50));
      await allowed.up();
      expect(fired, 1);
    });

    testWidgets('disabled does nothing', (tester) async {
      var fired = 0;
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        enabled: false,
        onTriggered: () => fired++,
        child: const ColoredBox(color: Colors.white),
      )));
      final TestGesture g = await tester.startGesture(tester.getCenter(find.byType(FmHoldRadiate)));
      await tester.pump(FmHoldRadiate.holdDuration + const Duration(milliseconds: 50));
      await g.up();
      expect(fired, 0);
    });

    testWidgets('a second finger is ignored', (tester) async {
      var fired = 0;
      await tester.pumpWidget(_wrap(FmHoldRadiate(
        onTriggered: () => fired++,
        child: const ColoredBox(color: Colors.white),
      )));
      final Offset c = tester.getCenter(find.byType(FmHoldRadiate));
      final TestGesture a = await tester.startGesture(c, pointer: 1);
      await tester.pump(const Duration(milliseconds: 300));
      final TestGesture b = await tester.startGesture(c + const Offset(30, 0), pointer: 2);
      await tester.pump(const Duration(milliseconds: 600));
      expect(fired, 1, reason: 'the first finger finished; the second did not restart or double-fire it');
      await a.up();
      await b.up();
    });
  });
}
