import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/pages/paywall_slides.dart';
import 'package:food_manager/pages/paywall_trial_page.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Provider implements PurchaseProvider {
  DateTime? purchase;
  DateTime? restoreResult;
  bool fail = false;

  @override
  Future<DateTime?> purchaseAnnual() async {
    if (fail) throw StateError('offline');
    return purchase;
  }

  @override
  Future<DateTime?> restore() async {
    if (fail) throw StateError('offline');
    return restoreResult;
  }
}

class _OfferProvider extends _Provider implements OfferSource {
  PaywallOffer? offer;

  @override
  Future<PaywallOffer?> currentOffer() async => offer;
}

void main() {
  late _Provider provider;
  late EntitlementService entitlement;

  // The test font is far wider than the app's own, so layout checks need the real one.
  setUpAll(() async {
    final FontLoader loader = FontLoader('PlusJakartaSans')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(
          File('fonts/PlusJakartaSans-Variable.ttf').readAsBytesSync())));
    await loader.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    provider = _Provider();
    entitlement =
        EntitlementService(provider: provider, settings: SettingsService());
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<bool>(
              MaterialPageRoute<bool>(
                  builder: (_) =>
                      PaywallPage(entitlement: entitlement, autoRotate: false)),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> toTrialPage(WidgetTester tester) async {
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
  }

  group('slides', () {
    test(
        'every paid Feature has a slide with a title, a subtitle and a screenshot',
        () {
      for (final Feature f in Feature.values) {
        final Iterable<PaywallSlide> forFeature =
            paywallSlides.where((PaywallSlide s) => s.feature == f);
        expect(forFeature, hasLength(1), reason: '$f needs exactly one slide');
        final PaywallSlide slide = forFeature.single;
        expect(slide.title, isNotEmpty);
        expect(slide.subtitle, isNotEmpty);
        expect(slide.screenshots, isNotEmpty);
      }
      expect(paywallSlides, hasLength(Feature.values.length));
    });
  });

  group('carousel', () {
    testWidgets('opens on the first slide with a way to continue and to close',
        (WidgetTester tester) async {
      await open(tester);
      expect(find.text(paywallSlides.first.title), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
    });

    testWidgets('swiping shows every slide in turn',
        (WidgetTester tester) async {
      await open(tester);
      for (int i = 0; i < paywallSlides.length; i++) {
        expect(find.text(paywallSlides[i].title), findsOneWidget,
            reason: 'slide $i');
        await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('names the 14 day trial under the slides, with no price',
        (WidgetTester tester) async {
      await open(tester);
      expect(find.textContaining('14-day free trial'), findsWidgets);
      expect(find.textContaining('£'), findsNothing);
    });

    testWidgets('a missing screenshot never breaks a slide',
        (WidgetTester tester) async {
      // The test bundle has no paywall images, so every slide here is on its fallback.
      await open(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(paywallSlides.first.title), findsOneWidget);
    });

    testWidgets('close leaves without unlocking anything',
        (WidgetTester tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(PaywallPage), findsNothing);
      expect(entitlement.isPremium, isFalse);
    });

    testWidgets('the connection note is shown for the online features',
        (WidgetTester tester) async {
      await open(tester);
      expect(
          find.textContaining('Your shopping lists stay free and work offline'),
          findsOneWidget);
    });
  });

  group('terms from Play', () {
    EntitlementService withOffer(PaywallOffer o) => EntitlementService(
        provider: provider, settings: SettingsService(), offer: o);

    testWidgets(
        'the trial page shows the trial length and price Play reports, not the built-in ones',
        (WidgetTester tester) async {
      entitlement =
          withOffer(const PaywallOffer(trialDays: 7, yearlyPrice: '£19.99'));
      await open(tester);
      expect(find.textContaining('7-day free trial'), findsWidgets);
      await toTrialPage(tester);
      expect(find.text('Start 7-day free trial'), findsOneWidget);
      expect(find.textContaining('£19.99'), findsWidgets);
      expect(find.textContaining('£25'), findsNothing);
      expect(find.textContaining('14'), findsNothing);
    });

    testWidgets(
        'terms arriving from Play while the paywall is open replace the built-in ones',
        (WidgetTester tester) async {
      final _OfferProvider offerProvider = _OfferProvider();
      entitlement = EntitlementService(
          provider: offerProvider, settings: SettingsService());
      await open(tester);
      expect(find.textContaining('14-day free trial'), findsWidgets);
      offerProvider.offer =
          const PaywallOffer(trialDays: 30, yearlyPrice: '£20');
      await entitlement.refreshOffer();
      await tester.pumpAndSettle();
      expect(find.textContaining('30-day free trial'), findsWidgets);
      expect(find.textContaining('14-day'), findsNothing);
    });

    testWidgets('a plan with no trial never promises one',
        (WidgetTester tester) async {
      entitlement =
          withOffer(const PaywallOffer(trialDays: 0, yearlyPrice: '£25'));
      await open(tester);
      expect(find.textContaining('free trial'), findsNothing);
      expect(find.textContaining('£25 a year'), findsOneWidget);
      await toTrialPage(tester);
      expect(find.textContaining('free trial'), findsNothing);
      expect(find.text('Start your subscription'), findsOneWidget);
      expect(find.textContaining('Day '), findsNothing);
    });
  });

  group('rotation', () {
    Future<void> openNoSettle(WidgetTester tester,
        {bool reduceMotion = false}) async {
      await tester.pumpWidget(MaterialApp(
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data:
              MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: PaywallPage(entitlement: entitlement),
      ));
      await tester.pump();
    }

    testWidgets('moves to the next slide by itself after about two seconds',
        (WidgetTester tester) async {
      await openNoSettle(tester);
      expect(find.text(paywallSlides[0].title), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.text(paywallSlides[0].title), findsOneWidget,
          reason: 'not yet');

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(paywallSlides[1].title), findsOneWidget);
    });

    testWidgets('the current dot fills like a loading bar',
        (WidgetTester tester) async {
      await openNoSettle(tester);
      double fill() => tester
          .widget<FractionallySizedBox>(
              find.byKey(const Key('paywall-dot-fill')))
          .widthFactor!;
      await tester.pump(const Duration(milliseconds: 100));
      final double early = fill();
      await tester.pump(const Duration(milliseconds: 1000));
      final double later = fill();
      expect(later, greaterThan(early));
      expect(later, inExclusiveRange(0.0, 1.0));
    });

    testWidgets('one dot per slide', (WidgetTester tester) async {
      await openNoSettle(tester);
      for (int i = 0; i < paywallSlides.length; i++) {
        expect(find.byKey(Key('paywall-dot-$i')), findsOneWidget,
            reason: 'dot $i');
      }
      expect(
          find.byKey(Key('paywall-dot-${paywallSlides.length}')), findsNothing);
    });

    testWidgets('swiping goes to the next slide and restarts the two seconds',
        (WidgetTester tester) async {
      await openNoSettle(tester);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(paywallSlides[1].title), findsOneWidget);

      // About 1 s since the swipe: still on slide 2, although 3.6 s have passed since opening.
      await tester.pump(const Duration(milliseconds: 1000));
      expect(find.text(paywallSlides[1].title), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(paywallSlides[2].title), findsOneWidget);
    });

    testWidgets('swiping back goes to the previous slide',
        (WidgetTester tester) async {
      await openNoSettle(tester);
      await tester.pump(const Duration(milliseconds: 2100));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(paywallSlides[1].title), findsOneWidget);

      await tester.fling(find.byType(PageView), const Offset(400, 0), 1000);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(paywallSlides[0].title), findsOneWidget);
    });

    testWidgets('holding a finger on a slide pauses it',
        (WidgetTester tester) async {
      await openNoSettle(tester);
      final TestGesture hold =
          await tester.startGesture(tester.getCenter(find.byType(PageView)));
      await tester.pump(const Duration(seconds: 5));
      expect(find.text(paywallSlides[0].title), findsOneWidget);

      await hold.up();
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(paywallSlides[1].title), findsOneWidget);
    });

    testWidgets(
        'goes round for ever: after the last slide comes the first, again and again',
        (WidgetTester tester) async {
      await openNoSettle(tester);
      // Three full rounds, checking each slide in turn, each held for its two seconds.
      for (int i = 0; i < paywallSlides.length * 3; i++) {
        expect(find.text(paywallSlides[i % paywallSlides.length].title),
            findsOneWidget,
            reason: 'step $i');
        await tester.pump(const Duration(milliseconds: 2100));
        await tester.pump(const Duration(milliseconds: 500));
      }
    });

    testWidgets('swiping back from the first slide goes to the last',
        (WidgetTester tester) async {
      await openNoSettle(tester);
      await tester.fling(find.byType(PageView), const Offset(400, 0), 1000);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(paywallSlides.last.title), findsOneWidget);
    });

    testWidgets('the current dot is 18 px wide, half its earlier length',
        (WidgetTester tester) async {
      await openNoSettle(tester);
      final double w =
          tester.getSize(find.byKey(const Key('paywall-dot-0'))).width;
      // 18 px plus the 3 px margin each side.
      expect(w, 24);
    });

    testWidgets('with reduced motion the slides do not move on their own',
        (WidgetTester tester) async {
      await openNoSettle(tester, reduceMotion: true);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text(paywallSlides[0].title), findsOneWidget);
    });
  });

  group('how the free trial works', () {
    testWidgets('Continue explains the trial before anything is bought',
        (WidgetTester tester) async {
      await open(tester);
      await toTrialPage(tester);

      expect(find.text('How your free trial works'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.textContaining('Day 12'), findsOneWidget);
      expect(find.textContaining('Day 14'), findsOneWidget);
      expect(find.text('Start 14-day free trial'), findsOneWidget);
      expect(find.text('Restore purchase'), findsOneWidget);
      expect(find.textContaining('Google Play'), findsWidgets);
      expect(find.textContaining('Apple'), findsNothing);
      expect(entitlement.isPremium, isFalse);
    });

    for (final Size size in const <Size>[
      Size(360, 800),
      Size(360, 640),
      Size(320, 568)
    ]) {
      testWidgets(
          'needs no scrolling and nothing is cut off on a ${size.width.toInt()}x${size.height.toInt()} phone',
          (WidgetTester tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await open(tester);
        await toTrialPage(tester);

        expect(
            find.descendant(
                of: find.byType(PaywallTrialPage),
                matching: find.byType(Scrollable)),
            findsNothing);
        for (final Finder f in <Finder>[
          find.text('How your free trial works'),
          find.text('Today'),
          find.text('Day 14'),
          find.text('Meal planner'),
          find.text('No ads'),
          find.text('Start 14-day free trial'),
          find.text('Restore purchase'),
        ]) {
          final Rect r = tester.getRect(f);
          expect(r.top, greaterThanOrEqualTo(0), reason: '$f');
          expect(r.bottom, lessThanOrEqualTo(size.height), reason: '$f');
          expect(r.right, lessThanOrEqualTo(size.width), reason: '$f');
        }
      });
    }

    testWidgets('lists every feature that is included',
        (WidgetTester tester) async {
      await open(tester);
      await toTrialPage(tester);
      for (final Feature f in Feature.values) {
        expect(find.text(f.label), findsOneWidget, reason: '$f');
      }
    });

    testWidgets('back returns to the carousel', (WidgetTester tester) async {
      await open(tester);
      await toTrialPage(tester);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text(paywallSlides.first.title), findsOneWidget);
    });

    testWidgets('a successful start closes the paywall and unlocks premium',
        (WidgetTester tester) async {
      provider.purchase = DateTime.now().add(const Duration(days: 365));
      await open(tester);
      await toTrialPage(tester);

      await tester.tap(find.text('Start 14-day free trial'));
      await tester.pumpAndSettle();

      expect(find.byType(PaywallPage), findsNothing);
      expect(find.text('How your free trial works'), findsNothing);
      expect(entitlement.isPremium, isTrue);
    });

    testWidgets('a cancelled purchase stays on the page with no error',
        (WidgetTester tester) async {
      await open(tester);
      await toTrialPage(tester);

      await tester.tap(find.text('Start 14-day free trial'));
      await tester.pumpAndSettle();

      expect(find.text('How your free trial works'), findsOneWidget);
      expect(find.textContaining("couldn't reach the store"), findsNothing);
      expect(entitlement.isPremium, isFalse);
    });

    testWidgets(
        'a failed purchase stays open with a plain message to try again',
        (WidgetTester tester) async {
      provider.fail = true;
      await open(tester);
      await toTrialPage(tester);

      await tester.tap(find.text('Start 14-day free trial'));
      await tester.pumpAndSettle();

      expect(find.text('How your free trial works'), findsOneWidget);
      expect(find.textContaining("couldn't reach the store"), findsOneWidget);
      expect(entitlement.isPremium, isFalse);
    });

    testWidgets('restore with nothing to restore says so',
        (WidgetTester tester) async {
      await open(tester);
      await toTrialPage(tester);

      await tester.tap(find.text('Restore purchase'));
      await tester.pumpAndSettle();

      expect(find.text('How your free trial works'), findsOneWidget);
      expect(find.textContaining('No previous purchase'), findsOneWidget);
    });

    testWidgets('a successful restore closes the paywall',
        (WidgetTester tester) async {
      provider.restoreResult = DateTime.now().add(const Duration(days: 200));
      await open(tester);
      await toTrialPage(tester);

      await tester.tap(find.text('Restore purchase'));
      await tester.pumpAndSettle();

      expect(find.byType(PaywallPage), findsNothing);
      expect(entitlement.isPremium, isTrue);
    });
  });
}
