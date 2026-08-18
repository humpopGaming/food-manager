import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: FmAppTheme.dark(),
    home: Scaffold(body: child),
  );
}

void main() {
  group('FmTopNavBar', () {
    testWidgets(
      'shows the title and no back/collaborators/share/overflow controls '
      'by default',
      (tester) async {
        await tester.pumpWidget(_wrap(const FmTopNavBar(title: 'Shopping lists')));

        expect(find.text('Shopping lists'), findsOneWidget);
        expect(find.byKey(const Key('fm-top-nav-back')), findsNothing);
        expect(find.byKey(const Key('fm-top-nav-collab')), findsNothing);
        expect(find.byKey(const Key('fm-top-nav-share')), findsNothing);
        expect(find.byType(PopupMenuButton<int>), findsNothing);
      },
    );

    testWidgets(
      'shows the back button when showBackButton is true, and invokes '
      'onBack when tapped',
      (tester) async {
        var backTapped = false;
        await tester.pumpWidget(
          _wrap(
            FmTopNavBar(
              title: 'Settings',
              showBackButton: true,
              onBack: () => backTapped = true,
            ),
          ),
        );

        expect(find.byKey(const Key('fm-top-nav-back')), findsOneWidget);
        await tester.tap(find.byKey(const Key('fm-top-nav-back')));
        await tester.pump();

        expect(backTapped, isTrue);
      },
    );

    testWidgets(
      'pads the title differently depending on whether the back button '
      'shows (navTitlePad: 0px with back, 10px without)',
      (tester) async {
        await tester.pumpWidget(
          _wrap(const FmTopNavBar(title: 'Shopping lists', showBackButton: false)),
        );
        Padding titlePad = tester.widget<Padding>(
          find.byKey(const Key('fm-top-nav-title-pad')),
        );
        expect((titlePad.padding as EdgeInsets).left, FmSpacing.topNavTitlePadNoBack);

        await tester.pumpWidget(
          _wrap(const FmTopNavBar(title: 'Settings', showBackButton: true)),
        );
        titlePad = tester.widget<Padding>(
          find.byKey(const Key('fm-top-nav-title-pad')),
        );
        expect((titlePad.padding as EdgeInsets).left, FmSpacing.topNavTitlePadWithBack);
      },
    );

    testWidgets(
      'truncates a long title to a single line with ellipsis',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            const FmTopNavBar(
              title: 'A shopping list with a genuinely enormous name that '
                  'would never fit on one line of a phone screen',
            ),
          ),
        );

        final Text text = tester.widget<Text>(find.textContaining('A shopping list'));
        expect(text.maxLines, 1);
        expect(text.overflow, TextOverflow.ellipsis);
        expect(text.softWrap, isFalse);
      },
    );

    testWidgets(
      'shows the collaborators icon only when showCollaboratorsIcon is '
      'true, and invokes onCollaboratorsTap when tapped',
      (tester) async {
        await tester.pumpWidget(
          _wrap(const FmTopNavBar(title: 'Whole foods')),
        );
        expect(find.byKey(const Key('fm-top-nav-collab')), findsNothing);

        var tapped = false;
        await tester.pumpWidget(
          _wrap(
            FmTopNavBar(
              title: 'Whole foods',
              showCollaboratorsIcon: true,
              onCollaboratorsTap: () => tapped = true,
            ),
          ),
        );
        expect(find.byKey(const Key('fm-top-nav-collab')), findsOneWidget);

        await tester.tap(find.byKey(const Key('fm-top-nav-collab')));
        await tester.pump();
        expect(tapped, isTrue);
      },
    );

    testWidgets(
      'shows the share icon only when showShareIcon is true, and invokes '
      'onShareTap when tapped',
      (tester) async {
        await tester.pumpWidget(
          _wrap(const FmTopNavBar(title: 'Whole foods')),
        );
        expect(find.byKey(const Key('fm-top-nav-share')), findsNothing);

        var tapped = false;
        await tester.pumpWidget(
          _wrap(
            FmTopNavBar(
              title: 'Whole foods',
              showShareIcon: true,
              onShareTap: () => tapped = true,
            ),
          ),
        );
        expect(find.byKey(const Key('fm-top-nav-share')), findsOneWidget);

        await tester.tap(find.byKey(const Key('fm-top-nav-share')));
        await tester.pump();
        expect(tapped, isTrue);
      },
    );

    testWidgets(
      'hides the overflow button entirely when menuOptions is empty',
      (tester) async {
        await tester.pumpWidget(_wrap(const FmTopNavBar(title: 'Settings')));
        expect(find.byType(PopupMenuButton<int>), findsNothing);
      },
    );

    testWidgets(
      'shows the overflow button and its options when menuOptions is '
      'non-empty; tapping an option invokes onSelect and closes the menu',
      (tester) async {
        var manageTapped = false;
        var settingsTapped = false;
        await tester.pumpWidget(
          _wrap(
            FmTopNavBar(
              title: 'Whole foods',
              menuOptions: <FmTopNavBarMenuOption>[
                FmTopNavBarMenuOption(
                  label: 'Manage categories',
                  onSelect: () => manageTapped = true,
                ),
                FmTopNavBarMenuOption(
                  label: 'Settings',
                  onSelect: () => settingsTapped = true,
                ),
              ],
            ),
          ),
        );

        expect(find.byType(PopupMenuButton<int>), findsOneWidget);
        expect(find.text('Manage categories'), findsNothing);

        await tester.tap(find.byType(PopupMenuButton<int>));
        await tester.pumpAndSettle();

        expect(find.text('Manage categories'), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();

        expect(settingsTapped, isTrue);
        expect(manageTapped, isFalse);
        expect(find.text('Manage categories'), findsNothing);
      },
    );

    testWidgets(
      'closes the overflow menu without invoking any option when tapping '
      'outside it',
      (tester) async {
        var tapped = false;
        await tester.pumpWidget(
          _wrap(
            FmTopNavBar(
              title: 'Whole foods',
              menuOptions: <FmTopNavBarMenuOption>[
                FmTopNavBarMenuOption(label: 'Delete list', onSelect: () => tapped = true),
              ],
            ),
          ),
        );

        await tester.tap(find.byType(PopupMenuButton<int>));
        await tester.pumpAndSettle();
        expect(find.text('Delete list'), findsOneWidget);

        // Tap the modal barrier well away from the menu itself.
        await tester.tapAt(const Offset(20, 500));
        await tester.pumpAndSettle();

        expect(find.text('Delete list'), findsNothing);
        expect(tapped, isFalse);
      },
    );

    testWidgets(
      'renders a danger option in the red/error color',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            FmTopNavBar(
              title: 'Whole foods',
              menuOptions: <FmTopNavBarMenuOption>[
                FmTopNavBarMenuOption(label: 'Delete list', danger: true, onSelect: () {}),
                FmTopNavBarMenuOption(label: 'Settings', onSelect: () {}),
              ],
            ),
          ),
        );

        await tester.tap(find.byType(PopupMenuButton<int>));
        await tester.pumpAndSettle();

        final Text dangerText = tester.widget<Text>(find.text('Delete list'));
        expect(dangerText.style!.color, _colors.red);

        final Text normalText = tester.widget<Text>(find.text('Settings'));
        expect(normalText.style!.color, _colors.textPrimary);
      },
    );
  });
}
