import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/meal_plan.dart';
import '../models/recipe.dart';
import '../services/error_reporting_service.dart';
import '../services/meal_plan_generator.dart';
import '../services/meal_planner_controller.dart';
import '../services/my_recipes_repository.dart';
import 'planner_excluded_page.dart';
import 'planner_loading.dart';
import 'planner_wizard.dart';
import 'recipe_account_gate.dart';
import 'recipe_widgets.dart' show FavouriteButton;

/// The Planner tab (#75): the filters the user chose (editable), a button to suggest meals, and the
/// suggestions with a regenerate and a favourite on each row. Accepting puts them on the calendar.
class PlannerSuggestionsTab extends StatefulWidget {
  const PlannerSuggestionsTab({
    required this.controller,
    required this.myRecipes,
    required this.gate,
    required this.onAccepted,
    required this.openRecipe,
    this.loadingDelay = const Duration(milliseconds: 1600),
    this.onError,
    this.today,
    this.initialPeople = 2,
    super.key,
  });

  final MealPlannerController controller;
  final MyRecipesRepository myRecipes;
  final RecipeAccountGate gate;

  /// Called with the plan's first day once the meals are on the calendar.
  final void Function(DateTime start) onAccepted;
  final void Function(BuildContext context, Recipe recipe) openRecipe;

  /// How long the "picking your meals" screen shows. Picking itself is instant; this is only so the
  /// moment is not a flicker.
  final Duration loadingDelay;
  final ErrorReporter? onError;

  /// "Today", for tests.
  final DateTime? today;

  /// What the first-run question "how many people" starts at.
  final int initialPeople;

  @override
  State<PlannerSuggestionsTab> createState() => _PlannerSuggestionsTabState();
}

class _PlannerSuggestionsTabState extends State<PlannerSuggestionsTab> {
  bool _generating = false;

  MealPlannerController get c => widget.controller;

  void _problem() {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(plannerProblemText(c.problem))));
  }

  Future<void> _suggest() async {
    if (_generating) return;
    setState(() => _generating = true);
    if (widget.loadingDelay > Duration.zero) await Future<void>.delayed(widget.loadingDelay);
    if (!mounted) return;
    c.generate();
    setState(() => _generating = false);
  }

  Future<void> _saveFirstRun(PlannerConfig config) async {
    if (await c.saveConfig(config)) {
      if (mounted) unawaited(_suggest());
    } else if (mounted) {
      _problem();
    }
  }

  Future<void> _editFilters() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => PlannerWizardPage(controller: c, styleTags: styleTagsFrom(c.availableRecipes)),
      ),
    );
  }

  Future<void> _regenerate(int index) async {
    final RegenerateResult result = c.regenerate(index);
    if (result.kind == RegenerateKind.noOther && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("That's every recipe that fits. Add more recipes or loosen the filters.")),
      );
    }
    final Recipe? offer = result.askNeverShow;
    if (offer != null && mounted) await _offerNeverShow(offer);
  }

  Future<void> _offerNeverShow(Recipe recipe) async {
    final bool? never = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        key: const Key('planner-never-dialog'),
        title: const Text('Not a fan?'),
        content: Text(
          'You have turned down "${recipe.title}" three times. Shall we stop suggesting it? '
          'You can change your mind in Excluded recipes.',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          FilledButton(
            key: const Key('planner-never-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Never show it'),
          ),
        ],
      ),
    );
    if (never == true && !await c.neverShow(recipe) && mounted) _problem();
  }

  Future<DateTime?> _pickStart(DateTime initial, String help) {
    final DateTime today = dateOnly(widget.today ?? DateTime.now());
    return showDatePicker(
      context: context,
      initialDate: initial.isBefore(today) ? today : initial,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
      helpText: help,
    );
  }

  /// "Mon 22, Tue 23 already have dinner planned": the user decides whether to go on.
  Future<bool> _confirmOverlaps(List<String> overlaps) async {
    if (overlaps.isEmpty) return true;
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        key: const Key('planner-overlap-dialog'),
        title: const Text('Some days are already planned'),
        content: Text('${overlaps.join('\n')}\n\nYour new meals will be added alongside them.'),
        actions: <Widget>[
          TextButton(
              key: const Key('planner-overlap-stop'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Stop')),
          FilledButton(
              key: const Key('planner-overlap-okay'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Okay')),
        ],
      ),
    );
    return go == true;
  }

  Future<void> _accept() async {
    final List<MealSuggestion> shown = c.suggestions;
    if (shown.isEmpty) return;
    final DateTime? start = await _pickStart(shown.first.date, 'Start the plan on');
    if (start == null || !mounted) return;
    if (!await _confirmOverlaps(c.overlapsForSuggestions(start)) || !mounted) return;
    if (await c.acceptSuggestions(start)) {
      widget.onAccepted(dateOnly(start));
    } else if (mounted) {
      _problem();
    }
  }

  Future<void> _useWeeklyMenu() async {
    final WeeklyMenu? menu = await showModalBottomSheet<WeeklyMenu>(
      context: context,
      builder: (BuildContext sheet) => SafeArea(
        child: ListenableBuilder(
          listenable: c,
          builder: (BuildContext context, Widget? child) => ListView(
            shrinkWrap: true,
            children: <Widget>[
              for (final WeeklyMenu m in c.weeklyMenus)
                ListTile(
                  key: Key('planner-menu-${m.id}'),
                  leading: const Icon(Icons.event_repeat),
                  title: Text(m.name),
                  subtitle: Text('${m.entries.length} ${m.entries.length == 1 ? 'meal' : 'meals'}'),
                  trailing: IconButton(
                    key: Key('planner-menu-delete-${m.id}'),
                    tooltip: 'Delete this weekly menu',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (!await c.deleteWeeklyMenu(m.id) && sheet.mounted) {
                        ScaffoldMessenger.of(sheet)
                            .showSnackBar(SnackBar(content: Text(plannerProblemText(c.problem))));
                      }
                    },
                  ),
                  onTap: () => Navigator.of(sheet).pop(m),
                ),
            ],
          ),
        ),
      ),
    );
    if (menu == null || !mounted) return;
    final DateTime tomorrow = dateOnly(widget.today ?? DateTime.now()).add(const Duration(days: 1));
    final DateTime? start = await _pickStart(tomorrow, 'Start the menu on');
    if (start == null || !mounted) return;
    if (!await _confirmOverlaps(c.overlapsForMenu(menu, start)) || !mounted) return;
    if (await c.useWeeklyMenu(menu, start)) {
      widget.onAccepted(dateOnly(start));
    } else if (mounted) {
      _problem();
    }
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[c, widget.myRecipes.own, widget.myRecipes.favourites]),
      builder: (BuildContext context, Widget? child) {
        if (!c.hasConfig) {
          return PlannerWizard(
            initial: PlannerConfig(people: widget.initialPeople),
            styleTags: styleTagsFrom(c.availableRecipes),
            onSave: _saveFirstRun,
          );
        }
        if (_generating) return ListView(children: const <Widget>[PlannerLoading()]);
        return ListView(
          key: const Key('planner-tab'),
          padding: context.fmDense(const EdgeInsets.fromLTRB(16, 8, 16, 32)),
          children: <Widget>[
            _filters(colors),
            SizedBox(height: context.fmSpace(16)),
            if (c.availableRecipes.isEmpty)
              _note(
                  colors,
                  'planner-no-recipes',
                  'The planner picks meals from your own recipes, and you have none yet. Add a few on the Recipes tab '
                      '(write them, or import them from a website), then come back.')
            else if (c.suggestions.isEmpty) ...<Widget>[
              if (c.weeklyMenus.isNotEmpty) ...<Widget>[
                OutlinedButton.icon(
                  key: const Key('planner-use-menu'),
                  onPressed: _useWeeklyMenu,
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.event_repeat),
                  label: const Text('Use a weekly menu'),
                ),
                SizedBox(height: context.fmSpace(12)),
              ],
              FilledButton.icon(
                key: const Key('planner-suggest'),
                onPressed: _suggest,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.auto_awesome),
                label: Text(c.weeklyMenus.isEmpty ? 'Suggest meals' : 'New plan'),
              ),
            ] else ...<Widget>[
              for (int i = 0; i < c.suggestions.length; i++) _row(colors, i, c.suggestions[i]),
              SizedBox(height: context.fmSpace(8)),
              FilledButton(
                key: const Key('planner-accept'),
                onPressed: c.suggestions.any((MealSuggestion s) => s.recipe != null) ? _accept : null,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: const Text('Accept this plan'),
              ),
              TextButton(
                key: const Key('planner-start-over'),
                onPressed: _suggest,
                child: const Text('Start again'),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _filters(FmColorScheme colors) {
    final PlannerConfig config = c.config;
    final List<String> chips = <String>[
      config.orderedMeals.map((MealType m) => m.label).join(' & '),
      '${config.days} ${config.days == 1 ? 'day' : 'days'}',
      '${config.people} ${config.people == 1 ? 'person' : 'people'}',
      if (config.style != null)
        switch (config.style!) {
          'favourites' => 'Family favourites',
          'quick' => 'Quick and easy',
          final String tag => labelFor(tag),
        },
      for (final String i in config.intolerances) labelFor(i),
      for (final String e in config.excluded) 'No $e',
    ];
    return Container(
      key: const Key('planner-filters'),
      padding: context.fmDense(const EdgeInsets.fromLTRB(12, 8, 4, 8)),
      decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final String label in chips) Chip(label: Text(label), visualDensity: VisualDensity.compact)
                ],
              ),
            ),
          ),
          PopupMenuButton<String>(
            key: const Key('planner-menu'),
            tooltip: 'More',
            onSelected: (String choice) {
              if (choice == 'filters') unawaited(_editFilters());
              if (choice == 'excluded') {
                unawaited(Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(builder: (_) => PlannerExcludedPage(controller: c)),
                ));
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              const PopupMenuItem<String>(
                  key: Key('planner-menu-filters'), value: 'filters', child: Text('Edit filters')),
              PopupMenuItem<String>(
                key: const Key('planner-menu-excluded'),
                value: 'excluded',
                child: Text('Excluded recipes${c.document.excluded.isEmpty ? '' : ' (${c.document.excluded.length})'}'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(FmColorScheme colors, int index, MealSuggestion s) {
    final Recipe? recipe = s.recipe;
    return Container(
      key: Key('planner-row-$index'),
      margin: context.fmDense(const EdgeInsets.only(bottom: 10)),
      padding: context.fmDense(const EdgeInsets.fromLTRB(16, 8, 4, 8)),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: FmShadow.card,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: InkWell(
              onTap: recipe == null ? null : () => widget.openRecipe(context, recipe),
              child: Padding(
                padding: context.fmDense(const EdgeInsets.symmetric(vertical: 6)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${dayLabel(s.date)} · ${s.meal.label}',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      recipe?.title ?? 'No ${s.meal.name} recipe fits your filters',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: recipe == null ? FontWeight.w500 : FontWeight.w700,
                        color: recipe == null ? colors.onSurfaceVariant : colors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            key: Key('planner-regen-$index'),
            tooltip: 'Try another',
            onPressed: () => unawaited(_regenerate(index)),
            icon: Icon(Icons.autorenew, color: colors.primary),
          ),
          if (recipe != null)
            FavouriteButton(recipe: recipe, myRecipes: widget.myRecipes, onError: widget.onError, gate: widget.gate)
          else
            const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _note(FmColorScheme colors, String key, String text) => Container(
        key: Key(key),
        padding: context.fmDense(const EdgeInsets.all(16)),
        decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
        child: Text(text, style: TextStyle(fontSize: 14, height: 1.4, color: colors.onSurface)),
      );
}
