import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/list/list_row.dart';
import 'package:food_manager/design/tokens/spacing.dart';
import 'package:food_manager/pages/list_view_options_page.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #171: list size and auto-delete have their own page, reached from a card in Settings.
void main() {
  late SettingsService settings;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = SettingsService();
  });

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(1080, 2700);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: ListViewOptionsPage(settingsService: settings),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the slider names, previews and saves each of the five sizes', (WidgetTester tester) async {
    await pump(tester);
    final Finder slider = find.byKey(const Key('settings-item-size-slider'));
    FmDensity preview() => tester.widget<FmListRow>(find.byType(FmListRow)).density;
    expect(tester.widget<Slider>(slider).divisions, 4);
    expect(preview(), FmDensity.small);

    for (final ListItemSize size in ListItemSize.values) {
      tester.widget<Slider>(slider).onChanged!(size.index.toDouble());
      await tester.pumpAndSettle();

      expect(find.text(size == ListItemSize.small ? 'Compact (Default)' : size.label), findsOneWidget);
      expect(preview(), size.density);
      expect(await settings.getListItemSize(), size);
    }
  });

  testWidgets('auto-delete can be changed here', (WidgetTester tester) async {
    await pump(tester);
    await tester.tap(find.text('30m'));
    await tester.pumpAndSettle();
    expect(find.text('30 minutes'), findsOneWidget);
    expect(await settings.getAutoDeleteMinutes(), AutoDeleteMinutes.thirty);
  });

  for (final double textScale in <double>[1.5, 2.0]) {
    testWidgets('no overflow at ${textScale}x text scale', (WidgetTester tester) async {
      await pump(tester, textScale: textScale);
      expect(tester.takeException(), isNull);
    });
  }
}
