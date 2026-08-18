import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('creating a list adds it to Lists Home without navigating away', (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    await tester.enterText(find.byType(TextField), 'Hardware Store');
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-list-bar-submit')));
    await settleRealIO(tester);

    expect(find.text('My List'), findsOneWidget);
    expect(find.text('Hardware Store'), findsOneWidget);
  });
}
