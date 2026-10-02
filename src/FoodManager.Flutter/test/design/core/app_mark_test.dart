import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/core/app_mark.dart';

void main() {
  testWidgets('renders the app icon asset at the requested size', (WidgetTester tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: FmAppMark(size: 40)),
    ));

    final Image image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, FmAppMark.asset);
    expect(tester.getSize(find.byType(FmAppMark)), const Size(40, 40));
  });

  testWidgets('is labelled for screen readers', (WidgetTester tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: FmAppMark(),
    ));

    expect(find.bySemanticsLabel('Food Manager'), findsOneWidget);
  });
}
