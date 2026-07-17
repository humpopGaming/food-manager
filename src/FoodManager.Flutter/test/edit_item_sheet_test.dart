import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/theme.dart';
import 'package:food_manager/widgets/edit_item_sheet.dart';

void main() {
  Future<void> pumpSheet(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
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
              ),
              child: const Text('open'),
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
}
