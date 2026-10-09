import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/entitlement_service.dart';
import 'coming_soon_page.dart';

/// Placeholder root tab until the Meal Planner (#75, premium plan phase 6) is built. Replaced the
/// Pantry & Fridge placeholder when #78 was dropped (2026-10-09). See `ComingSoonBody`'s header
/// for why the Stitch notify widget isn't rebuilt.
class MealPlannerPage extends StatelessWidget {
  const MealPlannerPage({required this.entitlement, super.key});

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
                  const ComingSoonHeader(title: 'Meal Planner'),
                  Expanded(
                    child: ComingSoonBody(
                      action: RemoveAdsButton(entitlement: entitlement),
                      icon: Icons.calendar_month,
                      title: 'Meal Planner is on its way',
                      message: "We're building weekly meal plans that fill your shopping list for you. Your "
                          'shopping lists work exactly as they do today in the meantime.',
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
