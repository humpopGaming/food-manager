import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/purchase_history_service.dart';

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  DateTime clock = DateTime.utc(2026, 10, 1);
  PurchaseHistoryService service() => PurchaseHistoryService(now: () => clock);

  setUp(() => clock = DateTime.utc(2026, 10, 1));

  Future<List<String>> names(
    PurchaseHistoryService s, {
    String prefix = '',
    Set<String> exclude = const <String>{},
    int limit = 5,
  }) async => s.suggest(prefix: prefix, exclude: exclude, limit: limit);

  test('ranks frequent items above rare ones', () async {
    final PurchaseHistoryService s = service();
    for (int i = 0; i < 3; i++) {
      await s.record('Milk');
    }
    await s.record('Eggs');
    await s.record('Eggs');

    expect(await names(s, prefix: ''), <String>['Milk', 'Eggs']);
  });

  test('recency outweighs an old habit', () async {
    final PurchaseHistoryService s = service();
    // Eggs: 10 adds, a year ago.
    clock = DateTime.utc(2025, 10, 1);
    for (int i = 0; i < 10; i++) {
      await s.record('Eggs');
    }
    // Oat milk: 3 adds, this week.
    clock = DateTime.utc(2026, 10, 1);
    for (int i = 0; i < 3; i++) {
      await s.record('Oat milk');
    }

    expect(await names(s), <String>['Oat milk', 'Eggs']);
  });

  test('an item left unbought decays below a newer one as the clock advances', () async {
    final PurchaseHistoryService s = service();
    for (int i = 0; i < 4; i++) {
      await s.record('Bread');
    }
    clock = DateTime.utc(2026, 10, 1).add(const Duration(days: 90));
    await s.record('Butter');
    await s.record('Butter');

    expect(await names(s), <String>['Butter', 'Bread']);
  });

  test('prefix matching is case-insensitive and also matches a later word', () async {
    final PurchaseHistoryService s = service();
    await s.record('Milk');
    await s.record('Oat milk');
    await s.record('Mince');
    await s.record('Bananas');

    expect(await names(s, prefix: 'mi'), unorderedEquals(<String>['Milk', 'Mince', 'Oat milk']));
    expect(await names(s, prefix: 'MILK'), unorderedEquals(<String>['Milk', 'Oat milk']));
    expect(await names(s, prefix: 'zzz'), isEmpty);
  });

  test('a name that starts with the prefix ranks above one that only matches a later word', () async {
    final PurchaseHistoryService s = service();
    await s.record('Oat milk');
    await s.record('Oat milk');
    await s.record('Milk');

    expect(await names(s, prefix: 'mi'), <String>['Milk', 'Oat milk']);
  });

  test('excludes items already on the list, ignoring case and surrounding space', () async {
    final PurchaseHistoryService s = service();
    await s.record('Milk');
    await s.record('Eggs');
    await s.record('Eggs');

    expect(await names(s, prefix: 'm', exclude: <String>{' MILK '}), isEmpty);
    expect(await names(s, exclude: <String>{'milk'}), <String>['Eggs']);
  });

  test('with no text typed, only habitual items (added more than once) are suggested', () async {
    final PurchaseHistoryService s = service();
    await s.record('Milk');
    await s.record('Milk');
    await s.record('One-off cake');

    expect(await names(s), <String>['Milk']);
    // ...but once the user types, a single add is enough.
    expect(await names(s, prefix: 'one'), <String>['One-off cake']);
  });

  test('limit caps the result and 0 returns nothing', () async {
    final PurchaseHistoryService s = service();
    for (final String n in <String>['A1', 'A2', 'A3', 'A4']) {
      await s.record(n);
      await s.record(n);
    }

    expect(await names(s, limit: 2), hasLength(2));
    expect(await names(s, limit: 0), isEmpty);
  });

  test('variants in case and spacing count as the same item and show the latest spelling', () async {
    final PurchaseHistoryService s = service();
    await s.record('oat milk');
    await s.record('  Oat   Milk ');

    expect(await names(s), <String>['Oat Milk']);
  });

  test('blank names are ignored', () async {
    final PurchaseHistoryService s = service();
    await s.record('   ');

    expect(await names(s, prefix: ''), isEmpty);
  });

  test('persists across a restart (a new instance reads the same file)', () async {
    await service().record('Milk');
    await service().record('Milk');

    expect(await names(service()), <String>['Milk']);
  });

  test('history is bounded: the weakest items are dropped past the cap', () async {
    final PurchaseHistoryService s = service();
    await s.record('Keeper');
    await s.record('Keeper');
    for (int i = 0; i < PurchaseHistoryService.maxItems + 10; i++) {
      await s.record('Item $i');
    }

    expect(await names(s, prefix: 'keeper'), <String>['Keeper']);
    expect(await s.count(), lessThanOrEqualTo(PurchaseHistoryService.maxItems));
  });

  test('clear forgets everything', () async {
    final PurchaseHistoryService s = service();
    await s.record('Milk');
    await s.record('Milk');
    await s.clear();

    expect(await names(s), isEmpty);
  });

  test('a corrupt history file degrades to no suggestions instead of throwing', () async {
    final Directory dir = await createTempDocumentsDir();
    File('${dir.path}/purchase_history.json').writeAsStringSync('not json {');

    final PurchaseHistoryService s = service();
    expect(await names(s), isEmpty);
    // ...and recording works again afterwards.
    await s.record('Milk');
    await s.record('Milk');
    expect(await names(s), <String>['Milk']);
  });
}
