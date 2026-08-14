import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

void main() {
  testWidgets(
    'FmCategoryHeader uppercases the label and shows a green bottom rule',
    (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: FmCategoryHeader(label: 'Dairy'),
        ),
      );

      expect(find.text('DAIRY'), findsOneWidget);
      expect(find.text('Dairy'), findsNothing);

      final DecoratedBox box = tester.widget<DecoratedBox>(
        find.byType(DecoratedBox).first,
      );
      final BoxDecoration decoration = box.decoration as BoxDecoration;
      expect(decoration.color, FmColors.canvas);
      final Border border = decoration.border! as Border;
      expect(border.bottom.color, FmColors.green);
      expect(border.bottom.width, FmBorderWidth.active);
    },
  );
}
