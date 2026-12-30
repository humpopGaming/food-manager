import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/about_page.dart';
import 'package:food_manager/pages/coming_soon_page.dart';
import 'package:food_manager/pages/how_it_works_page.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

/// #154: page headers grow with the phone's text size instead of clipping, and are still 64 high at
/// normal size (WCAG 2.1 AA 1.4.4).
void main() {
  setUp(createTempDocumentsDir);

  final Map<String, (String, Widget Function())> headers = <String, (String, Widget Function())>{
    'My Lists': ('My Lists', () => ListsHomePage(services: AppServices())),
    'coming soon': (
      'Meal Planner',
      () => Theme(
            data: FmAppTheme.of(Brightness.light),
            child: const Scaffold(body: Column(children: <Widget>[ComingSoonHeader(title: 'Meal Planner')])),
          ),
    ),
    'About': ('About Food Manager', () => AboutPage(services: AppServices(), version: '1.0.0', buildNumber: '1')),
    'How it works': ('How Food Manager works', () => HowItWorksPage(services: AppServices())),
  };

  for (final MapEntry<String, (String, Widget Function())> header in headers.entries) {
    for (final double scale in <double>[1.0, 2.0]) {
      testWidgets('the ${header.key} header fits its title at ${scale}x text', (tester) async {
        tester.view.physicalSize = const Size(1080, 2700); // 360 x 900 logical
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        await pumpWithRealIO(
          tester,
          MaterialApp(
            builder: (BuildContext context, Widget? child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: header.value.$2(),
          ),
        );

        expect(tester.takeException(), isNull, reason: 'no RenderFlex overflow');
        final Finder box = find.ancestor(of: find.text(header.value.$1), matching: find.byType(Container)).first;
        if (scale == 1.0) {
          expect(tester.getSize(box).height, 64);
        } else {
          expect(tester.getSize(box).height, greaterThanOrEqualTo(64));
          expect(tester.getRect(find.text(header.value.$1)).bottom, lessThanOrEqualTo(tester.getRect(box).bottom));
        }
      });
    }
  }

  testWidgets('the My Lists cards wrap rather than overflow at 2.0x text', (tester) async {
    tester.view.physicalSize = const Size(1080, 2700); // 360 x 900 logical
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final AppServices services = AppServices();
    await tester.runAsync(() async {
      final ShoppingList list = await services.listRepository.create('Weekend shop');
      await services.listRepository.updateItems(
        list.id,
        (List<ShoppingItem> items) async => items.addAll(<ShoppingItem>[
          for (int i = 0; i < 12; i++)
            ShoppingItem(
              id: '$i',
              name: 'Item $i',
              categoryId: 'other',
              quantity: 1,
              isStruck: i < 10,
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
        ]),
      );
      await services.listRepository.setHouseholdId(list.id, 'household-1', 'owner-device');
    });

    await pumpWithRealIO(
      tester,
      MaterialApp(
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: ListsHomePage(services: services),
      ),
    );

    expect(find.text('View items'), findsWidgets);
    expect(tester.takeException(), isNull, reason: 'no RenderFlex overflow');
  });
}
