import 'package:flutter/material.dart';

import '../design/design.dart';
import 'coming_soon_page.dart';

/// Placeholder root tab — see [FridgePage]'s header for why this exists and
/// how its visuals were sourced (spec 014, T-SL-17 follow-up; dark-mode
/// follow-up 2026-09-18).
class RecipesPage extends StatelessWidget {
  const RecipesPage({super.key});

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
                  const ComingSoonHeader(title: 'Recipes'),
                  const Expanded(
                    child: ComingSoonBody(
                      icon: Icons.menu_book,
                      title: 'Recipes are on their way',
                      message: "We're building recipe-to-list meal planning. Your shopping lists work "
                          'exactly as they do today in the meantime.',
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
