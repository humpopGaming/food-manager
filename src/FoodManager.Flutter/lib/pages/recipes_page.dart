import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/entitlement_service.dart';
import 'coming_soon_page.dart';

/// Placeholder root tab until Recipes (#76, premium plan phase 4) is built; free users get a
/// "Go Premium" button to the paywall. Visuals per spec 014, T-SL-17.
class RecipesPage extends StatelessWidget {
  const RecipesPage({required this.entitlement, super.key});

  final EntitlementService entitlement;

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
                  Expanded(
                    child: ComingSoonBody(
                      action: GoPremiumButton(entitlement: entitlement),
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
