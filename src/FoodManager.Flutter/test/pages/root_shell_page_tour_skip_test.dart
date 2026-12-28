import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/lists/edit_item_sheet.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/guided_tour_layer.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/guided_tour_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  Future<AppServices> pumpApp(WidgetTester tester) async {
    final AppServices services = AppServices(embedder: _NullEmbedder());
    await pumpWithRealIO(
      tester,
      MaterialApp(
        builder: (BuildContext context, Widget? child) => GuidedTourLayer(tour: services.guidedTour, child: child!),
        home: RootShellPage(services: services),
      ),
    );
    return services;
  }

  Future<void> settle(WidgetTester tester) async {
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 600));
    await settleRealIO(tester, cycles: 10);
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('guided-tour-next')).hitTestable());
    await settle(tester);
  }

  Future<List<String>> itemNames(WidgetTester tester, AppServices services) async {
    final List<ShoppingList> lists = (await tester.runAsync(services.listRepository.getAllOrdered))!;
    return lists.expand((ShoppingList l) => l.items).map((ShoppingItem i) => i.name).toList();
  }

  // Its own file (so its own process): a categorisation cache filled under another test's fake
  // clock never completes in a later test of the same file.
  testWidgets('skipping in the middle closes what the tour opened and deletes its item', (tester) async {
    final AppServices services = await pumpApp(tester);
    services.guidedTour.start(TourSource.settings);
    await settle(tester);
    for (int i = 0; i < 4; i++) {
      await next(tester);
    }
    expect(find.byType(FmEditItemSheet), findsOneWidget);

    await tester.tap(find.byKey(const Key('guided-tour-skip')));
    await settle(tester);

    expect(find.byType(FmEditItemSheet), findsNothing);
    expect(await itemNames(tester, services), isNot(contains('Test item')));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
