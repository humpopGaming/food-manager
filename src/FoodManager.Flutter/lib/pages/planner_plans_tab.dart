import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/meal_plan.dart';
import '../models/recipe.dart';
import '../services/meal_planner_controller.dart';
import 'planner_wizard.dart' show plannerProblemText;

const List<String> _weekdayNames = <String>[
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday'
];
const List<String> _weekdayShort = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const List<String> _monthShort = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec'
];

String _short(DateTime d) => '${d.day} ${_monthShort[d.month - 1]}';

/// The Plans tab (#75): the calendar. A week at a time, seven days from a date the user can change, with
/// breakfast, lunch and dinner for the chosen day, each able to hold several dishes.
class PlannerPlansTab extends StatefulWidget {
  const PlannerPlansTab({
    required this.controller,
    required this.openRecipe,
    this.weekStart,
    this.onAddToList,
    this.today,
    super.key,
  });

  final MealPlannerController controller;
  final void Function(BuildContext context, Recipe recipe) openRecipe;

  /// The first day to show. Changing it moves the calendar there.
  final DateTime? weekStart;

  /// Puts these meals' ingredients on a Shopping List; without it that button is not shown.
  final Future<void> Function(BuildContext context, List<PlanEntry> entries)? onAddToList;

  /// "Today", for tests.
  final DateTime? today;

  @override
  State<PlannerPlansTab> createState() => _PlannerPlansTabState();
}

class _PlannerPlansTabState extends State<PlannerPlansTab> {
  late DateTime _start = dateOnly(widget.weekStart ?? _today);
  late DateTime _selected = _initialSelected();

  MealPlannerController get c => widget.controller;
  DateTime get _today => dateOnly(widget.today ?? DateTime.now());

  DateTime _initialSelected() {
    final DateTime t = _today;
    final DateTime end = _day(_start, 6);
    return !t.isBefore(_start) && !t.isAfter(end) ? t : _start;
  }

  DateTime _day(DateTime from, int plus) => DateTime(from.year, from.month, from.day + plus);

  @override
  void didUpdateWidget(PlannerPlansTab old) {
    super.didUpdateWidget(old);
    final DateTime? next = widget.weekStart;
    if (next != null && next != old.weekStart) _go(dateOnly(next), pick: dateOnly(next));
  }

  void _go(DateTime start, {DateTime? pick}) {
    setState(() {
      _start = start;
      final DateTime end = _day(start, 6);
      final DateTime want = pick ?? _selected;
      _selected = !want.isBefore(start) && !want.isAfter(end) ? want : start;
    });
  }

  Future<void> _pickRange() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(_today.year - 1, _today.month, _today.day),
      lastDate: DateTime(_today.year + 2, _today.month, _today.day),
      helpText: 'Show the week starting',
    );
    if (picked != null) _go(dateOnly(picked), pick: dateOnly(picked));
  }

  void _problem() {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(plannerProblemText(c.problem))));
  }

  Future<void> _addDish(MealType meal) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheet) => _AddDishSheet(controller: c, day: _selected, meal: meal, onFailed: _problem),
    );
  }

  Future<void> _remove(PlanEntry entry) async {
    if (!await c.removeEntry(entry.id)) {
      if (mounted) _problem();
    }
  }

  Future<void> _saveMenu() async {
    final String? text = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => _MenuNameDialog(initial: 'Week of ${_short(_start)}'),
    );
    if (text == null || !mounted) return;
    if (await c.saveWeeklyMenu(text, _start)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved. You can use it again from the Planner tab.')),
        );
      }
    } else if (mounted) {
      _problem();
    }
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return ListenableBuilder(
      listenable: c,
      builder: (BuildContext context, Widget? child) {
        final DateTime end = _day(_start, 6);
        final List<PlanEntry> week = c.entriesBetween(_start, end);
        return ListView(
          key: const Key('plans-tab'),
          padding: context.fmDense(const EdgeInsets.fromLTRB(16, 8, 16, 32)),
          children: <Widget>[
            _header(colors, end),
            SizedBox(height: context.fmSpace(8)),
            _strip(colors),
            SizedBox(height: context.fmSpace(16)),
            Text(
              '${_weekdayNames[_selected.weekday - 1]}, ${_monthShort[_selected.month - 1]} ${_selected.day}',
              key: const Key('plans-day-title'),
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: colors.onSurface),
            ),
            if (week.isEmpty)
              Padding(
                padding: context.fmDense(const EdgeInsets.only(top: 8)),
                child: Container(
                  key: const Key('plans-empty'),
                  padding: context.fmDense(const EdgeInsets.all(14)),
                  decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    'Nothing planned for this week yet. Use the Planner tab to suggest meals, or add a dish to any day below.',
                    style: TextStyle(fontSize: 14, height: 1.4, color: colors.onSurface),
                  ),
                ),
              ),
            for (final MealType meal in MealType.values) _meal(colors, meal),
            if (week.isNotEmpty) ...<Widget>[
              SizedBox(height: context.fmSpace(16)),
              OutlinedButton.icon(
                key: const Key('plans-save-menu'),
                onPressed: _saveMenu,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.event_repeat),
                label: const Text('Save this week as a weekly menu'),
              ),
              if (widget.onAddToList != null) ...<Widget>[
                SizedBox(height: context.fmSpace(8)),
                FilledButton.icon(
                  key: const Key('plans-add-to-list'),
                  onPressed: () => unawaited(widget.onAddToList!(context, week)),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.playlist_add),
                  label: const Text("Add this week's ingredients to a list"),
                ),
              ],
            ],
          ],
        );
      },
    );
  }

  Widget _header(FmColorScheme colors, DateTime end) {
    return Row(
      children: <Widget>[
        IconButton(
          key: const Key('plans-prev'),
          tooltip: 'Previous week',
          onPressed: () => _go(_day(_start, -7), pick: _day(_selected, -7)),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: InkWell(
            key: const Key('plans-range'),
            borderRadius: BorderRadius.circular(8),
            onTap: _pickRange,
            child: Padding(
              padding: context.fmDense(const EdgeInsets.symmetric(vertical: 10)),
              child: Text(
                '${_short(_start)} – ${_short(end)}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: colors.onSurface),
              ),
            ),
          ),
        ),
        IconButton(
          key: const Key('plans-next'),
          tooltip: 'Next week',
          onPressed: () => _go(_day(_start, 7), pick: _day(_selected, 7)),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  Widget _strip(FmColorScheme colors) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < 7; i++)
          Expanded(
            child: Builder(builder: (BuildContext context) {
              final DateTime day = _day(_start, i);
              final bool selected = day == _selected;
              final bool planned = c.entriesOn(day).isNotEmpty;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Material(
                  color: selected ? colors.primary : colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    key: Key('plans-day-$i'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _selected = day),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 64),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Text(
                            _weekdayShort[day.weekday - 1],
                            style:
                                TextStyle(fontSize: 11, color: selected ? colors.onPrimary : colors.onSurfaceVariant),
                          ),
                          Text(
                            '${day.day}',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: selected ? colors.onPrimary : colors.onSurface,
                            ),
                          ),
                          Icon(Icons.circle,
                              size: 6,
                              color: planned ? (selected ? colors.onPrimary : colors.primary) : Colors.transparent),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
      ],
    );
  }

  Widget _meal(FmColorScheme colors, MealType meal) {
    final List<PlanEntry> entries = <PlanEntry>[
      for (final PlanEntry e in c.entriesOn(_selected))
        if (e.meal == meal) e
    ];
    return Padding(
      padding: context.fmDense(const EdgeInsets.only(top: 16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  meal.label,
                  style: TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: colors.onSurfaceVariant),
                ),
              ),
              TextButton.icon(
                key: Key('plans-add-${meal.name}'),
                onPressed: () => unawaited(_addDish(meal)),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add dish'),
              ),
            ],
          ),
          if (entries.isEmpty) Text('Nothing planned', style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
          for (final PlanEntry e in entries) _entry(colors, e),
        ],
      ),
    );
  }

  Widget _entry(FmColorScheme colors, PlanEntry entry) {
    final Recipe? recipe = c.recipeById(entry.recipeId);
    return Container(
      key: Key('plans-entry-${entry.id}'),
      margin: context.fmDense(const EdgeInsets.only(top: 8)),
      padding: context.fmDense(const EdgeInsets.fromLTRB(16, 6, 4, 6)),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: FmShadow.card,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: InkWell(
              onTap: () {
                if (recipe != null) {
                  widget.openRecipe(context, recipe);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('That recipe is no longer in your recipes.')),
                  );
                }
              },
              child: Padding(
                padding: context.fmDense(const EdgeInsets.symmetric(vertical: 6)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.title.isEmpty ? 'A removed recipe' : entry.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: recipe == null ? colors.onSurfaceVariant : colors.onSurface,
                      ),
                    ),
                    Text(
                      recipe == null ? 'No longer in your recipes' : 'Serves ${entry.servings}',
                      style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            key: Key('plans-remove-${entry.id}'),
            tooltip: 'Remove from the plan',
            onPressed: () => unawaited(_remove(entry)),
            icon: Icon(Icons.close, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Asks what to call a weekly menu. Owns its text box, so it is disposed with the dialog.
class _MenuNameDialog extends StatefulWidget {
  const _MenuNameDialog({required this.initial});

  final String initial;

  @override
  State<_MenuNameDialog> createState() => _MenuNameDialogState();
}

class _MenuNameDialogState extends State<_MenuNameDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save as a weekly menu'),
      content: TextField(
        key: const Key('plans-menu-name'),
        controller: _name,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Name'),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('plans-menu-save'),
          onPressed: () => Navigator.of(context).pop(_name.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Pick one of the user's recipes to put on a day's meal.
class _AddDishSheet extends StatefulWidget {
  const _AddDishSheet({required this.controller, required this.day, required this.meal, required this.onFailed});

  final MealPlannerController controller;
  final DateTime day;
  final MealType meal;
  final VoidCallback onFailed;

  @override
  State<_AddDishSheet> createState() => _AddDishSheetState();
}

class _AddDishSheetState extends State<_AddDishSheet> {
  String _query = '';
  late int _servings = widget.controller.config.people;
  bool _adding = false;

  Future<void> _choose(Recipe recipe) async {
    if (_adding) return;
    setState(() => _adding = true);
    final NavigatorState navigator = Navigator.of(context);
    final bool ok = await widget.controller.addDish(widget.day, widget.meal, recipe, _servings);
    if (ok) {
      navigator.pop();
    } else {
      if (mounted) setState(() => _adding = false);
      widget.onFailed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final String q = _query.trim().toLowerCase();
    final List<Recipe> all = widget.controller.availableRecipes;
    final List<Recipe> shown = <Recipe>[
      for (final Recipe r in all)
        if (q.isEmpty || r.title.toLowerCase().contains(q)) r
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: context.fmDense(const EdgeInsets.fromLTRB(16, 16, 16, 4)),
                child: Text(
                  'Add a ${widget.meal.name} dish',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: <Widget>[
                    Expanded(child: Text('Serves', style: TextStyle(color: colors.onSurfaceVariant))),
                    IconButton(
                      key: const Key('plans-dish-fewer'),
                      onPressed: _servings > 1 ? () => setState(() => _servings--) : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('$_servings',
                        key: const Key('plans-dish-servings'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    IconButton(
                      key: const Key('plans-dish-more'),
                      onPressed: _servings < 24 ? () => setState(() => _servings++) : null,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ),
              if (all.isEmpty)
                Padding(
                  padding: context.fmDense(const EdgeInsets.all(24)),
                  child: Text(
                    'You have no recipes yet. Add some on the Recipes tab first.',
                    key: const Key('plans-dish-none'),
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                )
              else ...<Widget>[
                Padding(
                  padding: context.fmDense(const EdgeInsets.fromLTRB(16, 0, 16, 8)),
                  child: TextField(
                    key: const Key('plans-dish-search'),
                    onChanged: (String v) => setState(() => _query = v),
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search your recipes'),
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: shown.length,
                    itemBuilder: (BuildContext context, int i) => ListTile(
                      key: Key('plans-dish-${shown[i].id}'),
                      title: Text(shown[i].title),
                      onTap: _adding ? null : () => unawaited(_choose(shown[i])),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
