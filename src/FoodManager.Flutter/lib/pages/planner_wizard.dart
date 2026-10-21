import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/meal_plan.dart';
import '../models/recipe.dart';
import '../services/meal_planner_controller.dart';
import 'tag_chip.dart';

/// The words to show when a planner change could not be saved.
String plannerProblemText(PlannerProblem? problem) => switch (problem) {
      PlannerProblem.changedElsewhere =>
        'Your planner was changed on another device, so we loaded the latest. Please check it and try again.',
      PlannerProblem.signedOut => 'You have been signed out. Sign in again to keep planning.',
      _ => "Couldn't save your planner. Check your connection and try again.",
    };

/// Tags from the user's own recipes that make sense as a "kind of meal" ("high protein", "comfort"):
/// everything except the meal and diet tags, which the planner already uses itself.
List<String> styleTagsFrom(Iterable<Recipe> recipes) {
  const Set<String> reserved = <String>{
    'breakfast',
    'lunch',
    'dinner',
    'gluten-free',
    'dairy-free',
    'vegetarian',
    'vegan',
    'quick',
  };
  final Map<String, int> counts = <String, int>{};
  for (final Recipe r in recipes) {
    for (final String raw in r.tags) {
      final String tag = raw.trim().toLowerCase();
      if (tag.isNotEmpty && !reserved.contains(tag)) counts[tag] = (counts[tag] ?? 0) + 1;
    }
  }
  final List<String> tags = counts.keys.toList()
    ..sort((String a, String b) =>
        counts[b]!.compareTo(counts[a]!) != 0 ? counts[b]!.compareTo(counts[a]!) : a.compareTo(b));
  return tags.take(8).toList();
}

String labelFor(String tag) => tag.isEmpty ? tag : '${tag[0].toUpperCase()}${tag.substring(1)}';

/// The planner's questions (#75): which meals, how many days, how many people, what kind of meals,
/// intolerances and foods to leave out. Used for the first run (inline) and for editing the filters later.
/// [onSave] saves the answers and says whether it worked.
class PlannerWizard extends StatefulWidget {
  const PlannerWizard({
    required this.initial,
    required this.styleTags,
    required this.onSave,
    this.saveLabel = 'Save and suggest meals',
    super.key,
  });

  final PlannerConfig initial;
  final List<String> styleTags;
  final Future<void> Function(PlannerConfig config) onSave;
  final String saveLabel;

  @override
  State<PlannerWizard> createState() => _PlannerWizardState();
}

class _PlannerWizardState extends State<PlannerWizard> {
  late Set<MealType> _meals = <MealType>{...widget.initial.meals};
  late int _days = widget.initial.days;
  late int _people = widget.initial.people;
  late String? _style = widget.initial.style;
  late Set<String> _intolerances = <String>{...widget.initial.intolerances};
  late List<String> _excluded = <String>[...widget.initial.excluded];
  final TextEditingController _excludedField = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _excludedField.dispose();
    super.dispose();
  }

  void _addExcluded() {
    final String term = _excludedField.text.trim();
    if (term.isEmpty) return;
    setState(() {
      if (!_excluded.any((String e) => e.toLowerCase() == term.toLowerCase()) && _excluded.length < 30) {
        _excluded = <String>[..._excluded, term.length > 40 ? term.substring(0, 40) : term];
      }
      _excludedField.clear();
    });
  }

  Future<void> _save() async {
    if (_saving || _meals.isEmpty) return;
    _addExcluded();
    setState(() => _saving = true);
    final PlannerConfig config = PlannerConfig(
      meals: _meals,
      days: _days,
      people: _people,
      style: _style,
      intolerances: _intolerances,
      excluded: _excluded,
    );
    try {
      await widget.onSave(config);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return ListView(
      key: const Key('planner-wizard'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: <Widget>[
        _heading(colors, 'Which meals?'),
        Wrap(
          spacing: 8,
          children: <Widget>[
            for (final MealType meal in MealType.values)
              fmFilterChip(
                context,
                key: Key('planner-meal-${meal.name}'),
                label: meal.label,
                selected: _meals.contains(meal),
                onSelected: (bool on) => setState(() {
                  if (on) {
                    _meals = <MealType>{..._meals, meal};
                  } else if (_meals.length > 1) {
                    _meals = <MealType>{..._meals}..remove(meal);
                  }
                }),
              ),
          ],
        ),
        const SizedBox(height: 4),
        _hint(
            colors,
            'The planner picks from your own recipes. Tag a recipe Breakfast, Lunch or Dinner to say when it suits; '
            'a recipe with no meal tag can be used for lunch and dinner.'),
        _heading(colors, 'How many days?'),
        _stepper(colors, 'planner-days', _days, 1, PlannerConfig.maxDays, (int v) => setState(() => _days = v)),
        _heading(colors, 'How many people are you cooking for?'),
        _stepper(colors, 'planner-people', _people, 1, PlannerConfig.maxPeople, (int v) => setState(() => _people = v)),
        _heading(colors, 'What kind of meals?'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            _styleChip('planner-style-any', 'Anything', null),
            _styleChip('planner-style-favourites', 'Family favourites', 'favourites'),
            _styleChip('planner-style-quick', 'Quick and easy', 'quick'),
            for (final String tag in widget.styleTags) _styleChip('planner-style-tag-$tag', labelFor(tag), tag),
          ],
        ),
        _hint(colors, 'Favourites are the recipes you have hearted. Quick means 30 minutes or less in total.'),
        _heading(colors, 'Any intolerances?'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            for (final String option in PlannerConfig.intoleranceOptions)
              fmFilterChip(
                context,
                key: Key('planner-intolerance-$option'),
                label: labelFor(option),
                selected: _intolerances.contains(option),
                onSelected: (bool on) => setState(() {
                  _intolerances =
                      on ? <String>{..._intolerances, option} : (<String>{..._intolerances}..remove(option));
                }),
              ),
          ],
        ),
        _hint(colors,
            "Only recipes you've tagged this way are suggested. We never guess from the ingredients, because a wrong guess matters."),
        _heading(colors, 'Foods to leave out'),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const Key('planner-excluded-field'),
                controller: _excludedField,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.none,
                onSubmitted: (_) => _addExcluded(),
                decoration: const InputDecoration(hintText: 'For example onions or mushrooms'),
              ),
            ),
            IconButton(
              key: const Key('planner-excluded-add'),
              tooltip: 'Leave this out',
              onPressed: _addExcluded,
              icon: Icon(Icons.add_circle, color: colors.primary, size: 32),
            ),
          ],
        ),
        if (_excluded.isNotEmpty)
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final String term in _excluded)
                InputChip(
                  key: Key('planner-excluded-$term'),
                  label: Text(term),
                  onDeleted: () => setState(() => _excluded = <String>[..._excluded]..remove(term)),
                ),
            ],
          ),
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('planner-wizard-save'),
          onPressed: _saving || _meals.isEmpty ? null : _save,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: Text(_saving ? 'Saving…' : widget.saveLabel),
        ),
      ],
    );
  }

  Widget _styleChip(String key, String label, String? value) => fmFilterChip(
        context,
        key: Key(key),
        label: label,
        selected: _style == value,
        onSelected: (_) => setState(() => _style = value),
      );

  Widget _heading(FmColorScheme colors, String text) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(text, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: colors.onSurface)),
      );

  Widget _hint(FmColorScheme colors, String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text, style: TextStyle(fontSize: 13, height: 1.4, color: colors.onSurfaceVariant)),
      );

  Widget _stepper(FmColorScheme colors, String key, int value, int min, int max, ValueChanged<int> onChanged) {
    return Row(
      children: <Widget>[
        IconButton.outlined(
          key: Key('$key-minus'),
          tooltip: 'Fewer',
          onPressed: value > min ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 56,
          child: Text(
            '$value',
            key: Key('$key-value'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: colors.onSurface),
          ),
        ),
        IconButton.outlined(
          key: Key('$key-plus'),
          tooltip: 'More',
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

/// The wizard on its own page, for editing the filters after the first run.
class PlannerWizardPage extends StatelessWidget {
  const PlannerWizardPage({required this.controller, required this.styleTags, super.key});

  final MealPlannerController controller;
  final List<String> styleTags;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) => Scaffold(
          backgroundColor: context.fmColors.canvas,
          appBar: AppBar(backgroundColor: context.fmColors.canvas, title: const Text('Planner filters')),
          body: SafeArea(
            child: PlannerWizard(
              initial: controller.config,
              styleTags: styleTags,
              saveLabel: 'Save filters',
              onSave: (PlannerConfig config) async {
                final NavigatorState navigator = Navigator.of(context);
                final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
                if (await controller.saveConfig(config)) {
                  navigator.pop(true);
                } else {
                  messenger.showSnackBar(SnackBar(content: Text(plannerProblemText(controller.problem))));
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}
