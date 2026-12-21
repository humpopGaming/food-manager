import 'package:flutter/material.dart';

/// One page of the first-launch onboarding tour: a large icon, a short headline and one or two
/// sentences on how to use a main feature. Kept as data so the copy can change without touching
/// [OnboardingTourPage]'s layout. Gestures named here must match the app: a test reads this list.
class OnboardingSlide {
  const OnboardingSlide({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;
}

const List<OnboardingSlide> onboardingSlides = <OnboardingSlide>[
  OnboardingSlide(
    icon: Icons.shopping_basket_outlined,
    title: 'Welcome to Food Manager',
    body: "A shopping list that sorts itself. Here's a quick look at what it can do.",
  ),
  OnboardingSlide(
    icon: Icons.checklist_rounded,
    title: 'A list for every shop',
    body: 'Add lists on My Lists and tap one to open it. Press and hold a list to rename it or change '
        'its icon and colour, and drag its handle to put your lists in order.',
  ),
  OnboardingSlide(
    icon: Icons.auto_awesome,
    title: "Type it, and it's sorted",
    body: 'Add an item at the bottom of a list and it goes straight into the right category. '
        "It's all worked out on your phone, so it works offline too.",
  ),
  OnboardingSlide(
    icon: Icons.shopping_cart_outlined,
    title: 'Shop at a glance',
    body: 'Tap an item to strike it through. Tap its box, or swipe it right, once it is in your trolley. '
        'Swipe left to delete it, and Undo puts it back.',
  ),
  OnboardingSlide(
    icon: Icons.edit_outlined,
    title: 'Change any item',
    body: 'Press and hold an item to edit its name, quantity, note or category. Move it to a different '
        'category and Food Manager remembers for next time.',
  ),
  OnboardingSlide(
    icon: Icons.category_outlined,
    title: "Categories in your shop's order",
    body: "Open a list's options (the three dots at the top), then Manage Categories, to add your own. Hold a "
        'category and drag it to match the way you walk round the shop. Hold it still to change its '
        'icon and colour.',
  ),
  OnboardingSlide(
    icon: Icons.group_outlined,
    title: 'Shop together',
    body: "Open a list's options, then Share List, to invite your household. Everyone sees the same list, "
        'and changes show up on every phone.',
  ),
  OnboardingSlide(
    icon: Icons.graphic_eq,
    title: 'Add items by voice',
    body: 'Connect Alexa in Settings. Then say "Alexa, open Food Manager" and name what you need, like '
        '"milk" or "two loaves of bread". Say "that\'s all" when you\'re done.',
  ),
];
