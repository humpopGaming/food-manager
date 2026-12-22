// Source: Stitch project "FreshList Shopping App"
// (`projects/5506409629029201803`), screen "Empty Shopping List - Sprout
// Market" (`screens/573b3b7ee43e453185153c21e9c0a8a9`), spec 014.
// Supersedes the prototype's bare "Nothing to grab." hero.
//
// Still DISTINCT from `FmAllDoneNotice` — that one fires when the list has
// items but every one is checked; this fires when the list has zero items.
//
// Deviation from the Stitch screen: the hero is a Material icon on a soft
// green glow, not the generated cart bitmap — that image is a remote URL and
// the shopping-list path is network-free (local-first), so it can't be
// fetched at render time.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/spacing.dart';

/// The shopping-list screen's true-empty state: no items on the list at all.
/// Distinct from `FmAllDoneNotice` — see this file's header.
class FmShoppingEmptyState extends StatelessWidget {
  const FmShoppingEmptyState({super.key, required this.onAddStaple, this.bottomInset = 0});

  /// Extra space below the content, so it can scroll clear of a bar floating over the page's
  /// bottom edge (the shopping list's add-item dock).
  final double bottomInset;

  /// Called with the tapped staple's name; the host adds it exactly as if
  /// it had been typed into the add bar.
  final ValueChanged<String> onAddStaple;

  static const List<String> staples = <String>[
    'Whole Milk',
    'Sourdough Loaf',
    'Hass Avocados',
    'Free Range Eggs',
    'Bananas',
  ];

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final TextTheme text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              // [bottomInset] keeps the last block clear of whatever floats over the page's foot.
              padding:
                  EdgeInsets.fromLTRB(FmSpacing.shoppingEmptyPadX, 24, FmSpacing.shoppingEmptyPadX, 24 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ExcludeSemantics(
                    child: Container(
                      width: 128,
                      height: 128,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: colors.greenMuted),
                      child: Icon(Icons.shopping_cart_outlined, size: 64, color: colors.green),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Your shopping list is empty',
                    textAlign: TextAlign.center,
                    style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: colors.textHi),
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: Text(
                      'Add your weekly groceries, fresh produce, and pantry staples below '
                      'to keep your kitchen running smoothly.',
                      textAlign: TextAlign.center,
                      style: text.bodyMedium?.copyWith(color: colors.textSecondary, height: 1.5),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'QUICK ADD STAPLES',
                    style: text.labelSmall?.copyWith(
                      color: colors.textMuted,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final String staple in staples)
                        ActionChip(
                          label: Text(staple),
                          avatar: Icon(Icons.add, size: 16, color: colors.green),
                          onPressed: () => onAddStaple(staple),
                          backgroundColor: colors.greenMuted,
                          side: BorderSide(color: colors.green.withValues(alpha: 0.25)),
                          shape: const StadiumBorder(),
                          labelStyle: text.labelMedium?.copyWith(color: colors.textHi, fontWeight: FontWeight.w500),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.surfaceCard,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.borderSubtle),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(Icons.lightbulb_outline, size: 18, color: colors.yellow),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              style: text.bodySmall?.copyWith(color: colors.textSecondary, height: 1.5),
                              children: <InlineSpan>[
                                TextSpan(
                                  text: 'Tip: ',
                                  style: TextStyle(fontWeight: FontWeight.w600, color: colors.textPrimary),
                                ),
                                const TextSpan(
                                  text: 'You can also use voice restock with Alexa, '
                                      'or invite family members to build this list together.',
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
