import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('shows the fresh-install default list', (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    expect(find.text('My List'), findsOneWidget);
  });
}
