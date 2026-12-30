import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/density_scope.dart';
import 'package:food_manager/design/tokens/spacing.dart';
import 'package:food_manager/services/settings_service.dart';

/// Issue #171: the item size applies to every page, not only the Shopping List.
void main() {
  late BuildContext context;
  final Widget probe = Builder(builder: (BuildContext c) {
    context = c;
    return const SizedBox();
  });

  testWidgets('spacing follows the chosen size, with Comfortable as the unchanged look', (WidgetTester tester) async {
    final ValueNotifier<ListItemSize> size = ValueNotifier<ListItemSize>(ListItemSize.medium);
    await tester.pumpWidget(MaterialApp(
      builder: (BuildContext c, Widget? child) => FmAppDensity(size: size, child: child!),
      home: probe,
    ));
    expect(context.fmSpace(16), 16);
    expect(context.fmDense(const EdgeInsets.fromLTRB(16, 8, 4, 12)), const EdgeInsets.fromLTRB(16, 8, 4, 12));

    final List<double> spaces = <double>[];
    for (final ListItemSize option in ListItemSize.values) {
      size.value = option;
      await tester.pumpAndSettle();
      spaces.add(context.fmSpace(16));
    }
    expect(spaces, <double>[...spaces]..sort());
    expect(spaces.toSet(), hasLength(ListItemSize.values.length));
  });

  testWidgets('only the top and bottom of an inset change, so side gutters stay put', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: FmDensityScope(density: FmDensity.tiny, child: probe)));
    final EdgeInsets dense = context.fmDense(const EdgeInsets.all(16));
    expect(dense.left, 16);
    expect(dense.right, 16);
    expect(dense.top, lessThan(16));
  });

  testWidgets('list tiles keep the 48dp touch target at the smallest size', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      builder: (BuildContext c, Widget? child) =>
          FmAppDensity(size: ValueNotifier<ListItemSize>(ListItemSize.tiny), child: child!),
      home: Scaffold(body: Column(children: <Widget>[ListTile(title: const Text('Milk'), onTap: () {})])),
    ));
    expect(tester.getSize(find.byType(ListTile)).height, greaterThanOrEqualTo(48));
  });

  testWidgets('without a scope, spacing is unchanged', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: probe));
    expect(context.fmSpace(14), 14);
  });
}
