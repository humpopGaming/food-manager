import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

/// Presses [finder] and keeps the finger still until the hold-to-edit ring has filled and fired,
/// then lifts. The replacement for the old double-tap in tests.
Future<void> holdToEdit(WidgetTester tester, Finder finder) async {
  final TestGesture gesture = await tester.startGesture(tester.getCenter(finder));
  await tester.pump(); // the ring's clock starts on the first frame
  await tester.pump(FmHoldRadiate.holdDuration + const Duration(milliseconds: 50));
  await gesture.up();
  await tester.pump();
}
