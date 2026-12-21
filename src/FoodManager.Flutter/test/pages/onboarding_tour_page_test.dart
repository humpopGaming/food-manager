import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/onboarding_slides.dart';
import 'package:food_manager/pages/onboarding_tour_page.dart';

void main() {
  /// Opens the tour over a plain page, so a test can see it close again.
  Future<void> openTour(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(OnboardingTourPage.route()),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  test('the tour covers every main feature the user asked for', () {
    final String all = onboardingSlides.map((OnboardingSlide s) => '${s.title} ${s.body}').join(' ').toLowerCase();
    expect(all, contains('list')); // create and edit lists
    expect(all, contains('category')); // auto-sorting into categories
    expect(all, contains('press and hold an item')); // edit an item
    expect(all, contains('manage categories')); // create and order categories
    expect(all, contains('share')); // household sharing
    expect(all, contains('alexa')); // voice
  });

  testWidgets('starts on the first slide and Next walks through every slide to Get started', (tester) async {
    await openTour(tester);

    expect(find.text(onboardingSlides.first.title), findsOneWidget);
    expect(find.bySemanticsLabel('Page 1 of ${onboardingSlides.length}'), findsOneWidget);

    for (int i = 1; i < onboardingSlides.length; i++) {
      expect(find.text('Get started'), findsNothing);
      await tester.tap(find.byKey(const Key('onboarding-next')));
      await tester.pumpAndSettle();
      expect(find.text(onboardingSlides[i].title), findsOneWidget);
    }

    expect(find.byKey(const Key('onboarding-next')), findsNothing);
    await tester.tap(find.byKey(const Key('onboarding-done')));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingTourPage), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('Skip closes the tour from any slide', (tester) async {
    await openTour(tester);
    await tester.tap(find.byKey(const Key('onboarding-next')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('onboarding-skip')));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingTourPage), findsNothing);
  });

  testWidgets('slides can be swiped as well as tapped through', (tester) async {
    await openTour(tester);
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();

    expect(find.text(onboardingSlides[1].title), findsOneWidget);
    expect(find.bySemanticsLabel('Page 2 of ${onboardingSlides.length}'), findsOneWidget);
  });

  testWidgets('large text never overflows a slide', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(size: Size(360, 640), textScaler: TextScaler.linear(2)),
      child: MaterialApp(home: OnboardingTourPage()),
    ));
    for (int i = 0; i < onboardingSlides.length; i++) {
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (i < onboardingSlides.length - 1) {
        await tester.tap(find.byKey(const Key('onboarding-next')));
      }
    }
  });

  test('the tour route has its own name for analytics', () {
    expect(OnboardingTourPage.route().settings.name, '/onboarding');
  });
}
