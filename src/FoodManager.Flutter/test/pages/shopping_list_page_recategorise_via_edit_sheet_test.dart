import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/hold_to_edit.dart';
import 'package:food_manager/models/category_correction.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';

import '../test_support.dart';

// Spec 015, US2 (item 3): the edit-item sheet (opened by double-tapping an
// item's name) now offers a category dropdown; changing it recategorises
// the item and — only when the category actually changed — records a
// CategoryCorrection, exactly like drag-to-recategorise.

const String _produceId = '00000000-0000-0000-0000-000000000000';
const String _dairyId = '00000000-0001-0001-0001-000000000000';

/// Always reports "no embedding available" — this test checks categoryId/
/// correction bookkeeping, not AI suggestion quality, so the real ONNX
/// embedder's isolate spawn + model load is an unnecessary cost. Matches
/// shopping_list_page_reorder_test.dart's identical precedent.
class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

ShoppingItem _item(String name, String categoryId) {
  final DateTime now = DateTime.now().toUtc();
  return ShoppingItem(id: '', name: name, categoryId: categoryId, createdAt: now, updatedAt: now);
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets(
      'holding an item, picking a different category in the edit '
      'sheet, and pressing Done recategorises the item and records a '
      'correction', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(embedder: _NullEmbedder());
      list = (await services.listRepository.getAllOrdered()).first;
      await services.shoppingListRepositoryFor(list).add(_item('Apples', _produceId));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    expect(find.text('Produce'), findsOneWidget);
    expect(find.text('Dairy'), findsNothing); // no Dairy section yet — no items in it

    await holdToEdit(tester, find.text('Apples'));
    await tester.pumpAndSettle();

    // The edit drawer is open, pre-selecting Apples' current category (Produce).
    expect(find.byKey(const Key('fm-edit-item-category-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('fm-edit-item-category-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('fm-edit-item-category-option-$_dairyId')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('fm-edit-item-save')));
    await tester.pumpAndSettle();

    // Apples now shows under a (newly-appeared) DAIRY section.
    expect(find.text('Dairy'), findsOneWidget);
    expect(find.text('Produce'), findsNothing);

    await settleRealIO(tester);

    final List<ShoppingItem> reloaded =
        (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    expect(reloaded.firstWhere((ShoppingItem i) => i.name == 'Apples').categoryId, _dairyId);

    final List<CategoryCorrection> corrections =
        (await tester.runAsync(() => services.correctionService.getAll()))!;
    expect(
      corrections.any(
        (CategoryCorrection c) =>
            c.itemName == 'Apples' && c.originalCategoryId == _produceId && c.correctedCategoryId == _dairyId,
      ),
      isTrue,
    );
  });

  // Deliberately a separate test (not appended after the one above, which
  // uses settleRealIO — see test_support.dart's doc comment) even though
  // both are short: keeps each interaction's real-I/O budget isolated.
  testWidgets(
      'leaving the category dropdown untouched in the edit sheet does not '
      'record a correction', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(embedder: _NullEmbedder());
      list = (await services.listRepository.getAllOrdered()).first;
      await services.shoppingListRepositoryFor(list).add(_item('Apples', _produceId));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await holdToEdit(tester, find.text('Apples'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('fm-edit-item-save')));
    await tester.pumpAndSettle();

    expect(find.text('Produce'), findsOneWidget);

    await settleRealIO(tester);

    final List<CategoryCorrection> corrections =
        (await tester.runAsync(() => services.correctionService.getAll()))!;
    expect(corrections, isEmpty);
  });

  testWidgets("saving an Item in a Category this phone doesn't have leaves its Category alone", (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(embedder: _NullEmbedder());
      list = (await services.listRepository.getAllOrdered()).first;
      await services.shoppingListRepositoryFor(list).add(_item('Apples', 'another-members-category'));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await holdToEdit(tester, find.text('Apples'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-edit-item-save')));
    await tester.pumpAndSettle();
    await settleRealIO(tester);

    final List<ShoppingItem> reloaded =
        (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    expect(reloaded.firstWhere((ShoppingItem i) => i.name == 'Apples').categoryId, 'another-members-category');
    expect((await tester.runAsync(() => services.correctionService.getAll()))!, isEmpty);
  });
}
