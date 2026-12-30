import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/list/list_row.dart';
import 'package:food_manager/design/tokens/spacing.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #171: five item sizes, Compact by default, none below the 48dp touch target.
void main() {
  test('sizes run smallest to largest, with Compact in the middle', () {
    expect(ListItemSize.values.map((ListItemSize s) => s.label),
        <String>['Tiny', 'Extra compact', 'Compact', 'Comfortable', 'Spacious']);
    expect(ListItemSize.values.map((ListItemSize s) => s.density), FmDensity.values);
  });

  test('someone who never chose a size gets Compact', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SettingsService settings = SettingsService();
    expect(settings.itemSizeNotifier.value, ListItemSize.small);
    expect(await settings.getListItemSize(), ListItemSize.small);
  });

  for (final ListItemSize saved in <ListItemSize>[ListItemSize.small, ListItemSize.medium, ListItemSize.large]) {
    test('a size saved before this change (${saved.name}) is kept', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{'list_item_size': saved.name});
      expect(await SettingsService().getListItemSize(), saved);
    });
  }

  // Card height plus the gap under it.
  const Map<FmDensity, double> pitch = <FmDensity, double>{
    FmDensity.tiny: 52,
    FmDensity.extraSmall: 60,
    FmDensity.small: 74,
    FmDensity.medium: 80,
    FmDensity.large: 88,
  };

  for (final MapEntry<FmDensity, double> entry in pitch.entries) {
    testWidgets('a ${entry.key.name} row takes ${entry.value}dp and keeps 48dp targets', (WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(children: <Widget>[
            FmListRow(
              title: 'Milk',
              note: 'Semi skimmed',
              qty: '2',
              showCheckbox: true,
              cardStyle: true,
              density: entry.key,
              onToggle: (_) {},
              onTitleTap: () {},
            ),
          ]),
        ),
      ));

      expect(tester.getSize(find.byType(FmListRow)).height, entry.value);
      final Finder targets = find.descendant(of: find.byType(FmListRow), matching: find.byType(GestureDetector));
      for (final Element target in targets.evaluate()) {
        expect(target.size!.height, greaterThanOrEqualTo(48));
      }
    });
  }
}
