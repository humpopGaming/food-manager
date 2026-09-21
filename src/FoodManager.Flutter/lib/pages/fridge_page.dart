import 'package:flutter/material.dart';

import '../design/design.dart';
import 'coming_soon_page.dart';

/// Placeholder root tab (spec 014, T-SL-17 follow-up; visuals rebuilt to
/// match Stitch's "Coming Soon - Pantry & Recipes" screen, dark-mode
/// follow-up 2026-09-18 — see `ComingSoonBody`'s header for why its
/// fictional notify widget isn't rebuilt). This tab exists only to give
/// Stitch's persistent 4-icon bar a real destination without inventing
/// fridge/pantry functionality that isn't spec'd anywhere — see
/// `RootShellPage`.
class FridgePage extends StatelessWidget {
  const FridgePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) {
          final FmColorScheme colors = context.fmColors;
          return Scaffold(
            backgroundColor: colors.canvas,
            body: SafeArea(
              child: Column(
                children: <Widget>[
                  const ComingSoonHeader(title: 'Pantry & Fridge'),
                  const Expanded(
                    child: ComingSoonBody(
                      icon: Icons.kitchen,
                      title: 'Pantry & Fridge is on its way',
                      message: "We're building smart pantry tracking and expiry reminders. Your shopping "
                          'lists work exactly as they do today in the meantime.',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
