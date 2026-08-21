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
  group('FmSettingsGroup', () {
    testWidgets('renders uppercased eyebrow, card, and rows in order',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsGroup(
            eyebrow: 'About',
            rows: <FmSettingsRow>[
              FmSettingsRow(label: 'Version', value: '2.4.1'),
            ],
          ),
        ),
      );

      expect(find.text('ABOUT'), findsOneWidget);
      expect(find.text('Version'), findsOneWidget);
      expect(find.text('2.4.1'), findsOneWidget);

      final Container card =
          tester.widget<Container>(find.byKey(const Key('fm-settings-group-card')));
      final BoxDecoration deco = card.decoration! as BoxDecoration;
      expect(deco.color, _colors.surfaceCard);
      expect(deco.border, Border.all(color: _colors.border));
      expect(deco.borderRadius, BorderRadius.circular(0));
    });

    testWidgets('shows description when provided, omits it when not',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsGroup(
            eyebrow: 'Shared lists',
            description: 'Join a list someone else has shared with you.',
            rows: <FmSettingsRow>[
              FmSettingsRow(label: 'Accept shared list', chevron: true),
            ],
          ),
        ),
      );
      expect(
        find.text('Join a list someone else has shared with you.'),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _wrap(
          const FmSettingsGroup(
            eyebrow: 'About',
            rows: <FmSettingsRow>[
              FmSettingsRow(label: 'Version', value: '2.4.1'),
            ],
          ),
        ),
      );
      expect(find.textContaining('Join a list'), findsNothing);
    });

    testWidgets('draws a divider between rows but not before the first',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsGroup(
            eyebrow: 'Checked items',
            rows: <FmSettingsRow>[
              FmSettingsRow(label: 'After 5 minutes'),
              FmSettingsRow(label: 'After 10 minutes', selected: true),
              FmSettingsRow(label: 'After 20 minutes'),
            ],
          ),
        ),
      );

      expect(find.byKey(const Key('fm-settings-group-divider-1')), findsOneWidget);
      expect(find.byKey(const Key('fm-settings-group-divider-2')), findsOneWidget);

      final Container divider = tester
          .widget<Container>(find.byKey(const Key('fm-settings-group-divider-1')));
      expect(divider.color, _colors.border);
    });

    testWidgets('single row: no dividers rendered', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsGroup(
            eyebrow: 'About',
            rows: <FmSettingsRow>[
              FmSettingsRow(label: 'Version', value: '2.4.1'),
            ],
          ),
        ),
      );
      expect(find.byKey(const Key('fm-settings-group-divider-1')), findsNothing);
    });

    testWidgets(
        'long row content on a 360dp-wide screen does not overflow (regression)',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmSettingsGroup(
            eyebrow: 'About',
            rows: <FmSettingsRow>[
              FmSettingsRow(
                label: 'Version',
                value: '2.4.1-debug+2026081501.a1b2c3d4e5f6.longbuildmeta',
              ),
            ],
          ),
          width: 360,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
