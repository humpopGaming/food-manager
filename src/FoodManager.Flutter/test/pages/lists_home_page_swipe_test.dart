import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('swiping a list row always reverts and never removes it', (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    await tester.drag(find.text('My List'), const Offset(80, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // snap-back animation

    expect(find.text('My List'), findsOneWidget);
  });
}
