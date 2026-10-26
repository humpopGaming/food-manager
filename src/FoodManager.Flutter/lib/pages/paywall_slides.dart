import '../services/entitlement_service.dart';

/// One page of the paywall carousel: a paid [Feature], a title that sells the benefit, and one or
/// two real screenshots of it (`assets/paywall/`, captured by `integration_test/paywall_screenshots_test.dart`).
class PaywallSlide {
  const PaywallSlide({
    required this.feature,
    required this.title,
    required this.subtitle,
    required this.screenshots,
  });

  final Feature feature;
  final String title;
  final String subtitle;

  /// Asset paths, front screenshot last. A missing file shows a plain placeholder, never an error.
  final List<String> screenshots;
}

/// One slide per [Feature], most persuasive first. A test fails if a new Feature has no slide.
const List<PaywallSlide> paywallSlides = <PaywallSlide>[
  PaywallSlide(
    feature: Feature.mealPlanner,
    title: "Know what's for dinner, all week",
    subtitle:
        'Plan the week on a calendar, then send every ingredient to your shopping list in one tap.',
    screenshots: <String>[
      'assets/paywall/meal_planner_1.png',
      'assets/paywall/meal_planner_2.png'
    ],
  ),
  PaywallSlide(
    feature: Feature.recipes,
    title: "Keep the recipes you'll actually cook",
    subtitle:
        'Save your own, import any recipe from a website, and scale it to however many are eating.',
    screenshots: <String>[
      'assets/paywall/recipes_1.png',
      'assets/paywall/recipes_2.png'
    ],
  ),
  PaywallSlide(
    feature: Feature.listPrediction,
    title: 'Your list, half-written before you start',
    subtitle: 'Smart suggestions learn what you buy and offer it as you type.',
    screenshots: <String>['assets/paywall/list_prediction_1.png'],
  ),
  PaywallSlide(
    feature: Feature.moreIcons,
    title: 'Make every list your own',
    subtitle:
        'Over a hundred category icons and a full palette, so your list looks the way you think.',
    screenshots: <String>[
      'assets/paywall/more_icons_1.png',
      'assets/paywall/more_icons_2.png'
    ],
  ),
  PaywallSlide(
    feature: Feature.adFree,
    title: 'Shop without interruptions',
    subtitle: 'No adverts, ever. Just your list.',
    screenshots: <String>['assets/paywall/ad_free_1.png'],
  ),
];
