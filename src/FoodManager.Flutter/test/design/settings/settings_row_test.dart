import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child, {double width = 400}) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(
      body: SizedBox(width: width, child: child),
    ),
  );
}

void main() {
  group('FmSettingsRow', () {
    testWidgets('read-only value row: mono yellow value, no chevron, no checkmark',
        (tester) async {
      await tester.pumpWidget(
        _wrap(const FmSettingsRow(label: 'Version', value: '2.4.1')),
      );

      expect(find.text('Version'), findsOneWidget);
      expect(find.text('2.4.1'), findsOneWidget);
      final Text value = tester.widget<Text>(find.byKey(const Key('fm-settings-row-value')));
      expect(value.style!.color, _colors.yellow);
      expect(value.style!.fontFamily, FmTypography.numberFontFamily);
      expect(find.byKey(const Key('fm-settings-row-chevron')), findsNothing);
      expect(find.byKey(const Key('fm-settings-row-checkmark')), findsNothing);
    });

    testWidgets('chevron-only navigational row (Accept shared list)', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        _wrap(
          FmSettingsRow(
            label: 'Accept shared list',
            chevron: true,
            onTap: () => tapped = true,
          ),
        ),
      );

      expect(find.byKey(const Key('fm-settings-row-chevron')), findsOneWidget);
      expect(find.byKey(const Key('fm-settings-row-trailing-text')), findsNothing);
      expect(find.byKey(const Key('fm-settings-row-checkmark')), findsNothing);

      await tester.tap(find.text('Accept shared list'));
      expect(tapped, isTrue);
    });

    testWidgets('trailing text + chevron (Delete after)', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsRow(
            label: 'Delete after',
            trailingText: '10 minutes',
            chevron: true,
          ),
        ),
      );

      expect(find.text('10 minutes'), findsOneWidget);
      expect(find.byKey(const Key('fm-settings-row-chevron')), findsOneWidget);
      final Text trailing =
          tester.widget<Text>(find.byKey(const Key('fm-settings-row-trailing-text')));
      expect(trailing.style!.color, _colors.textMuted);
    });

    testWidgets('trailing text alone, no chevron (Signed in as)', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsRow(
            label: 'Signed in as',
            trailingText: 'me@example.com',
          ),
        ),
      );

      expect(find.text('me@example.com'), findsOneWidget);
      expect(find.byKey(const Key('fm-settings-row-chevron')), findsNothing);
    });

    testWidgets('selected: green checkmark, bold label, no chevron/value',
        (tester) async {
      await tester.pumpWidget(
        _wrap(const FmSettingsRow(label: '10 minutes', selected: true)),
      );

      expect(find.byKey(const Key('fm-settings-row-checkmark')), findsOneWidget);
      final Text label = tester.widget<Text>(find.text('10 minutes'));
      expect(label.style!.fontWeight, FontWeight.w600);
      expect(find.byKey(const Key('fm-settings-row-chevron')), findsNothing);
    });

    testWidgets('unselected picker row: medium weight, textPrimary', (tester) async {
      await tester.pumpWidget(
        _wrap(const FmSettingsRow(label: '5 minutes')),
      );

      final Text label = tester.widget<Text>(find.text('5 minutes'));
      expect(label.style!.fontWeight, FontWeight.w500);
      expect(label.style!.color, _colors.textPrimary);
    });

    testWidgets('danger: red label', (tester) async {
      await tester.pumpWidget(
        _wrap(const FmSettingsRow(label: 'Delete list', danger: true)),
      );

      final Text label = tester.widget<Text>(find.text('Delete list'));
      expect(label.style!.color, _colors.red);
    });

    testWidgets('no value/selected/chevron/trailingText: no trailing widget at all',
        (tester) async {
      await tester.pumpWidget(
        _wrap(const FmSettingsRow(label: 'Sign out')),
      );

      expect(find.byKey(const Key('fm-settings-row-chevron')), findsNothing);
      expect(find.byKey(const Key('fm-settings-row-checkmark')), findsNothing);
      expect(find.byKey(const Key('fm-settings-row-value')), findsNothing);
      expect(find.byKey(const Key('fm-settings-row-trailing-text')), findsNothing);
    });

    testWidgets('label is Expanded with ellipsis (overflow bug-class check)',
        (tester) async {
      await tester.pumpWidget(
        _wrap(const FmSettingsRow(label: 'Version', value: '2.4.1')),
      );
      final Text label = tester.widget<Text>(find.text('Version'));
      expect(label.maxLines, 1);
      expect(label.overflow, TextOverflow.ellipsis);
      expect(
        find.ancestor(of: find.text('Version'), matching: find.byType(Expanded)),
        findsOneWidget,
      );
    });

    // Regression: a long device/version string on a narrow 360dp phone must
    // not overflow (missing Expanded/Flexible on a trailing text node is a
    // recurring bug class in this project — see FmItemRow/FmCategoryRow).
    testWidgets(
        'long value on a 360dp-wide screen does not overflow (regression)',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsRow(
            label: 'Version',
            value: '2.4.1-debug+2026081501.a1b2c3d4e5f6',
          ),
          width: 360,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'long trailing text + chevron on a 360dp-wide screen does not overflow (regression)',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsRow(
            label: 'Delete after',
            trailingText: 'Twenty five thousand six hundred minutes exactly',
            chevron: true,
          ),
          width: 360,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'long trailing text (no chevron) on a 360dp-wide screen does not overflow (regression)',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsRow(
            label: 'Signed in as',
            trailingText: 'a.genuinely.long.email.address.for.testing@example-domain.co.uk',
          ),
          width: 360,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'long label on a 412dp-wide screen does not overflow (regression)',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsRow(
            label:
                'A genuinely enormous settings row label that would never fit on one line',
            trailingText: 'Value',
            chevron: true,
          ),
          width: 412,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
