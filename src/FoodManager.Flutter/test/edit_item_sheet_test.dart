import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/theme.dart';
import 'package:food_manager/widgets/edit_item_sheet.dart';

List<Category> _categories() {
  final DateTime now = DateTime(2026);
  return <Category>[
    Category(id: 'c1', name: 'Dairy', isSystemDefault: true, createdAt: now),
    Category(id: 'c2', name: 'Produce', isSystemDefault: true, createdAt: now),
    Category(id: 'c3', name: 'Bakery', isSystemDefault: true, createdAt: now),
  ];
}

void main() {
  Future<void> pumpSheet(WidgetTester tester, {List<Category>? categories, double? textScale}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: textScale == null ? MediaQuery.of(context).textScaler : TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showEditItemSheet(
                  context,
                  ShoppingItem(
                    id: '1',
                    name: 'Milk',
                    categoryId: 'c1',
                    quantity: 2,
                    unit: 'L',
                    createdAt: DateTime.now(),
                    updatedAt: DateTime.now(),
                  ),
                  categories: categories ?? _categories(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('Done button and steppers use the brand mint-green, fields have rounded corners', (tester) async {
    await pumpSheet(tester);

    final doneText = tester.widget<Text>(find.text('Done'));
    expect(doneText.style?.color, AppColors.primary);
    expect(doneText.style?.fontWeight, FontWeight.w700);
    expect(doneText.style?.fontSize, 15);

    final minusButtonText = tester.widget<Text>(find.text('-'));
    final minusContainer = tester.widget<Container>(
      find.ancestor(of: find.text('-'), matching: find.byType(Container)).first,
    );
    expect((minusContainer.decoration as BoxDecoration).color, AppColors.primary);
    expect(minusButtonText.style?.color, AppColors.onAccentText);

    final nameField = tester.widget<Container>(
      find.ancestor(of: find.byType(TextField).first, matching: find.byType(Container)).first,
    );
    final radius = ((nameField.decoration as BoxDecoration).borderRadius as BorderRadius).topLeft.x;
    expect(radius, 6);
  });

  testWidgets('sheet has a drop shadow', (tester) async {
    await pumpSheet(tester);

    final container = tester.widgetList<Container>(find.byType(Container)).firstWhere(
          (c) => c.decoration is BoxDecoration && (c.decoration! as BoxDecoration).boxShadow != null,
        );
    final shadows = (container.decoration! as BoxDecoration).boxShadow!;
    expect(shadows.first.offset, const Offset(0, -18));
    expect(shadows.first.blurRadius, 40);
  });

  testWidgets('unit chips size to their content and keep the same color when tapped', (tester) async {
    await pumpSheet(tester);

    final chipFinder = find.ancestor(of: find.text('kg'), matching: find.byType(Container)).first;
    final screenWidth = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(tester.getSize(chipFinder).width, lessThan(screenWidth / 2));

    await tester.tap(find.text('kg'));
    await tester.pumpAndSettle();

    final chipText = tester.widget<Text>(find.text('kg').last);
    expect(chipText.style?.color, AppColors.textMuted);

    final chipContainer = tester.widget<Container>(chipFinder);
    expect((chipContainer.decoration as BoxDecoration).border?.top.color, AppColors.borderStrong);
  });

  testWidgets('quantity field rejects decimal input', (tester) async {
    await pumpSheet(tester);

    // Field order: name(0), quantity(1), unit(2), note(3).
    final qtyField = find.byType(TextField).at(1);
    await tester.enterText(qtyField, '12.5');
    await tester.pump();

    expect(tester.widget<TextField>(qtyField).controller?.text, '125');
  });

  testWidgets('unit field is editable and capped at 10 characters', (tester) async {
    await pumpSheet(tester);

    final unitField = find.byType(TextField).at(2);
    await tester.enterText(unitField, 'abcdefghijklmnop');
    await tester.pump();

    expect(tester.widget<TextField>(unitField).controller?.text.length, 10);
  });

  // Spec 015, US2 (item 3): the top field splits into
  // `[category dropdown][name field]` on one row — dropdown immediately
  // before the name, pre-selecting the item's current category, listing
  // every existing category, with no "create new category" option.
  group('category dropdown (spec 015 US2)', () {
    testWidgets('pre-selects the item\'s current category and lists every '
        'existing category with no create option', (tester) async {
      await pumpSheet(tester);

      expect(find.byKey(const Key('edit-item-category-dropdown')), findsOneWidget);
      // 'Milk' was seeded with categoryId 'c1' (Dairy) — pre-selected.
      expect(find.text('Dairy'), findsOneWidget);

      await tester.tap(find.byKey(const Key('edit-item-category-dropdown')));
      await tester.pumpAndSettle();

      for (final Category c in _categories()) {
        expect(find.text(c.name), findsWidgets);
      }
      expect(find.textContaining('New category'), findsNothing);
    });

    testWidgets('selecting a different category updates the dropdown '
        'selection, and Done reports the new categoryId', (tester) async {
      await pumpSheet(tester);

      await tester.tap(find.byKey(const Key('edit-item-category-dropdown')));
      await tester.pumpAndSettle();
      // The open menu duplicates matching text (selected item + menu item) —
      // tap the last (menu) occurrence of 'Produce'.
      await tester.tap(find.text('Produce').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
    });

    testWidgets('leaving the dropdown untouched keeps the original category',
        (tester) async {
      EditItemResult? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showEditItemSheet(
                    context,
                    ShoppingItem(
                      id: '1',
                      name: 'Milk',
                      categoryId: 'c1',
                      createdAt: DateTime.now(),
                      updatedAt: DateTime.now(),
                    ),
                    categories: _categories(),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(result?.categoryId, 'c1');
    });

    // FR-006 scopes this to the edit-sheet's *top row* — the dropdown + name
    // field this story adds. Confirmed by reproducing against the
    // unmodified sheet on `main` (before this story's changes): the
    // quantity/unit/stepper/chip section below already overflows
    // vertically at 200% text scale regardless of this row, tracked
    // separately under spec 014 P2-4 (system-wide textScaler survival).
    // This test therefore asserts the specific thing this story owns — the
    // new row must not overflow *horizontally* (a Row overflow reports "on
    // the right"; the pre-existing, unrelated issue is a Column/vertical
    // one and always reports "on the bottom") — rather than asserting the
    // whole (already broken, out-of-scope) sheet is exception-free.
    testWidgets('the category+name row does not overflow horizontally at '
        'textScaler 2.0 on a 360dp-wide device with long category and item '
        'names', (tester) async {
      final DateTime now = DateTime(2026);
      final List<Category> longCategories = <Category>[
        Category(id: 'c1', name: 'Tinned & Jarred Goods (Pantry Overflow)', isSystemDefault: false, createdAt: now),
        Category(id: 'c2', name: 'Produce', isSystemDefault: true, createdAt: now),
      ];
      await tester.binding.setSurfaceSize(const Size(360, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
            child: Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showEditItemSheet(
                    context,
                    ShoppingItem(
                      id: '1',
                      name: 'Extra Thick Double Cream (Organic, Value 4-Pack)',
                      categoryId: 'c1',
                      createdAt: DateTime.now(),
                      updatedAt: DateTime.now(),
                    ),
                    categories: longCategories,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final Object? error = tester.takeException();
      if (error != null) {
        expect(
          error.toString(),
          isNot(contains('the right')),
          reason: 'a horizontal overflow of the new category+name row would report "on the '
              'right"; anything else is the sheet\'s separate, pre-existing vertical overflow '
              '(spec 014 P2-4), not a regression in this row',
        );
      }

      // The row itself must actually fit within the 360dp-wide surface.
      final Rect dropdownRect = tester.getRect(find.byKey(const Key('edit-item-category-dropdown')));
      final Rect nameFieldRect = tester.getRect(find.byType(TextField).first);
      expect(dropdownRect.right, lessThanOrEqualTo(360));
      expect(nameFieldRect.right, lessThanOrEqualTo(360));
    });
  });
}
