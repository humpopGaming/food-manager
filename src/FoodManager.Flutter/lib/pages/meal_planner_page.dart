import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/meal_plan.dart';
import '../models/recipe.dart';
import '../services/entitlement_service.dart';
import 'paywall_page.dart';
import '../services/error_reporting_service.dart';
import '../services/meal_planner_controller.dart';
import '../services/my_recipes_repository.dart';
import 'coming_soon_page.dart';
import 'page_segments.dart';
import 'planner_plans_tab.dart';
import 'planner_suggestions_tab.dart';
import 'recipe_account_gate.dart';

/// The Meal Planner root tab (#75). Free users keep the "Go Premium" upsell. Premium users (gated on
/// [Feature.mealPlanner], constitution Principle V) plan their week from their own recipes: a Planner tab
/// (filters, suggestions) and a Plans tab (the calendar). The plan is kept on their account, so like the
/// other Premium features it needs a connection and says so plainly when there is none.
class MealPlannerPage extends StatelessWidget {
  const MealPlannerPage({
    required this.entitlement,
    this.controller,
    this.myRecipes,
    this.openRecipe,
    this.gate = RecipeAccountGate.open,
    this.onAddToList,
    this.defaultPeople,
    this.onError,
    this.loadingDelay = const Duration(milliseconds: 1600),
    this.today,
    super.key,
  });

  final EntitlementService entitlement;

  /// The planner's brain; without it (and the pieces below) a Premium user sees "on its way".
  final MealPlannerController? controller;
  final MyRecipesRepository? myRecipes;

  /// Opens a recipe's page.
  final void Function(BuildContext context, Recipe recipe)? openRecipe;
  final RecipeAccountGate gate;

  /// Puts planned meals' ingredients on a Shopping List; without it that option is not shown.
  final Future<void> Function(BuildContext context, List<PlanEntry> entries)? onAddToList;

  /// The user's "I usually cook for N", which the wizard starts "how many people" at.
  final Future<int> Function()? defaultPeople;
  final ErrorReporter? onError;
  final Duration loadingDelay;

  /// "Today", for tests.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    // A free user is shown the paywall slideshow in place of the whole tab.
    return ValueListenableBuilder<bool>(
      valueListenable: entitlement.isPremiumListenable,
      builder: (BuildContext context, bool _, Widget? child) {
        if (!entitlement.has(Feature.mealPlanner)) {
          return PaywallPage(entitlement: entitlement, initialFeature: Feature.mealPlanner, embedded: true);
        }
        return Theme(
          data: FmAppTheme.of(Theme.of(context).brightness),
          child: Builder(
            builder: (BuildContext context) {
              final FmColorScheme colors = context.fmColors;
              final MealPlannerController? planner = controller;
              final MyRecipesRepository? recipes = myRecipes;
              final void Function(BuildContext, Recipe)? open = openRecipe;
              return Scaffold(
                backgroundColor: colors.canvas,
                body: SafeArea(
                  child: Column(
                    children: <Widget>[
                      const ComingSoonHeader(title: 'Meal Planner'),
                      Expanded(
                        child: planner == null || recipes == null || open == null
                            ? const ComingSoonBody(
                                icon: Icons.calendar_month,
                                title: 'Plan your week',
                                message: 'Pick meals from your own recipes, see the week on a calendar and turn it '
                                    'into a shopping list. Your shopping lists work exactly as they do today.',
                              )
                            : _PlannerHome(
                                controller: planner,
                                myRecipes: recipes,
                                openRecipe: open,
                                gate: gate,
                                onAddToList: onAddToList,
                                defaultPeople: defaultPeople,
                                onError: onError,
                                loadingDelay: loadingDelay,
                                today: today,
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _PlannerHome extends StatefulWidget {
  const _PlannerHome({
    required this.controller,
    required this.myRecipes,
    required this.openRecipe,
    required this.gate,
    required this.onAddToList,
    required this.defaultPeople,
    required this.onError,
    required this.loadingDelay,
    required this.today,
  });

  final MealPlannerController controller;
  final MyRecipesRepository myRecipes;
  final void Function(BuildContext context, Recipe recipe) openRecipe;
  final RecipeAccountGate gate;
  final Future<void> Function(BuildContext context, List<PlanEntry> entries)? onAddToList;
  final Future<int> Function()? defaultPeople;
  final ErrorReporter? onError;
  final Duration loadingDelay;
  final DateTime? today;

  @override
  State<_PlannerHome> createState() => _PlannerHomeState();
}

class _PlannerHomeState extends State<_PlannerHome> {
  /// 0 = Planner, 1 = Plans. Chosen once the planner has loaded: Plans once the wizard has been done.
  int? _tab;
  DateTime? _planStart;
  int _people = 2;

  MealPlannerController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      _people = (await widget.defaultPeople?.call() ?? 2).clamp(1, PlannerConfig.maxPeople);
    } catch (e, st) {
      widget.onError?.call(e, st, 'planner.defaultPeople');
    }
    await widget.myRecipes.load();
    await c.load();
    if (mounted && c.status == PlannerStatus.ready) setState(() => _tab ??= c.hasConfig ? 1 : 0);
  }

  Future<void> _signIn() async {
    if (await widget.gate.ensureSignedIn(context, what: 'plan your meals') && mounted) await _load();
  }

  /// The meals are on the calendar: show the week they start in, then offer the shopping list.
  Future<void> _onAccepted(DateTime start) async {
    setState(() {
      _planStart = start;
      _tab = 1;
    });
    final Future<void> Function(BuildContext, List<PlanEntry>)? toList = widget.onAddToList;
    if (toList == null || c.lastAdded.isEmpty) return;
    final List<PlanEntry> added = c.lastAdded;
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        key: const Key('planner-list-offer'),
        title: const Text('Add the ingredients to a list?'),
        content: const Text('We can put everything these meals need on a shopping list, adding up the amounts.'),
        actions: <Widget>[
          TextButton(
              key: const Key('planner-list-no'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('No thanks')),
          FilledButton(
              key: const Key('planner-list-yes'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Yes, add them')),
        ],
      ),
    );
    if (yes == true && mounted) await toList(context, added);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (BuildContext context, Widget? child) {
        switch (c.status) {
          case PlannerStatus.loading:
            return const Center(child: CircularProgressIndicator(key: Key('planner-busy')));
          case PlannerStatus.unavailable:
            return _message(
              context,
              key: 'planner-unavailable',
              icon: Icons.cloud_off,
              title: "Can't reach your planner",
              text: 'Planning needs a connection, because your plans are kept on your account. Check yours and try '
                  'again. Your shopping lists are not affected.',
              button: 'Retry',
              onPressed: _load,
            );
          case PlannerStatus.signedOut:
            return _message(
              context,
              key: 'planner-signed-out',
              icon: Icons.person_outline,
              title: 'Sign in to plan your meals',
              text: 'Your plans are kept on your Food Manager account, so you can get them back on a new phone.',
              button: 'Sign in',
              onPressed: _signIn,
            );
          case PlannerStatus.ready:
            break;
        }
        final int tab = _tab ?? (c.hasConfig ? 1 : 0);
        return Column(
          children: <Widget>[
            PageSegments(
              children: <Widget>[
                PageSegment(
                  key: const Key('planner-tab-planner'),
                  label: 'Planner',
                  selected: tab == 0,
                  onTap: () => setState(() => _tab = 0),
                ),
                PageSegment(
                  key: const Key('planner-tab-plans'),
                  label: 'Plans',
                  selected: tab == 1,
                  onTap: () => setState(() => _tab = 1),
                ),
              ],
            ),
            Expanded(
              child: tab == 0
                  ? PlannerSuggestionsTab(
                      controller: c,
                      myRecipes: widget.myRecipes,
                      gate: widget.gate,
                      onAccepted: (DateTime start) => unawaited(_onAccepted(start)),
                      openRecipe: widget.openRecipe,
                      loadingDelay: widget.loadingDelay,
                      onError: widget.onError,
                      today: widget.today,
                      initialPeople: _people,
                    )
                  : PlannerPlansTab(
                      controller: c,
                      openRecipe: widget.openRecipe,
                      weekStart: _planStart,
                      onAddToList: widget.onAddToList,
                      today: widget.today,
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _message(
    BuildContext context, {
    required String key,
    required IconData icon,
    required String title,
    required String text,
    required String button,
    required Future<void> Function() onPressed,
  }) {
    final FmColorScheme colors = context.fmColors;
    return Center(
      key: Key(key),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 40, color: colors.outline),
            SizedBox(height: context.fmSpace(12)),
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface)),
            const SizedBox(height: 6),
            Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.4, color: colors.onSurfaceVariant)),
            SizedBox(height: context.fmSpace(16)),
            FilledButton(key: const Key('planner-retry'), onPressed: () => unawaited(onPressed()), child: Text(button)),
          ],
        ),
      ),
    );
  }
}
