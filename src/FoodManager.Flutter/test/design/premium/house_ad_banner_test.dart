import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';

void main() {
  testWidgets('shows the remove-ads offer and calls onTap', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: Scaffold(body: FmHouseAdBanner(onTap: () => taps++)),
    ));

    expect(find.text('Remove ads'), findsOneWidget);
    expect(find.text('Ad'), findsOneWidget);
    await tester.tap(find.byType(FmHouseAdBanner));
    expect(taps, 1);
  });

  testWidgets('meets the 48dp minimum tap target', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: Scaffold(body: FmHouseAdBanner(onTap: () {})),
    ));
    expect(tester.getSize(find.byType(FmHouseAdBanner)).height, greaterThanOrEqualTo(48));
  });
}
