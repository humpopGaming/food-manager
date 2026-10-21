import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/meal_plan.dart';
import '../models/recipe.dart';
import 'error_reporting_service.dart';
import 'meal_plan_generator.dart';
import 'my_recipes_repository.dart';
import 'planner_repository.dart';

enum PlannerStatus {
  /// Reading the account's planner.
  loading,

  /// Loaded, and editable.
  ready,

  /// No connection (or the server is having trouble): a plain message with Retry.
  unavailable,

  /// Nobody is signed in, or the session ended: a prompt to sign in.
  signedOut,
}

/// What regenerating one suggestion did.
enum RegenerateKind { replaced, noOther, empty }

class RegenerateResult {
  const RegenerateResult(this.kind, {this.askNeverShow});

  final RegenerateKind kind;

  /// Set once the same recipe has been turned away three times this session: the UI offers "never show
  /// this again".
  final Recipe? askNeverShow;
}

/// The Meal Planner's brain (#75): holds the account's planner document, suggests meals from the user's
/// own recipes, and applies every change the screens make. Pages bind to it and call its methods; the
/// rules live here and in [MealPlanGenerator], and storage in [PlannerRepository].
///
/// Every change is saved to the account first and only then shown, so a failure (no connection, another
/// device saved first) leaves everything as it was and the method returns false. [problem] says why.
class MealPlannerController extends ChangeNotifier {
  MealPlannerController({
    required PlannerRepository repository,
    required MyRecipesRepository recipes,
    MealPlanGenerator? generator,
    DateTime Function()? now,
    String Function()? newId,
    ErrorReporter? onError,
  })  : _repository = repository,
        _recipes = recipes,
        _generator = generator ?? MealPlanGenerator(),
        _now = now ?? DateTime.now,
        _newId = newId ?? (() => const Uuid().v4()),
        _onError = onError;

  /// A recipe turned away this many times in one go gets the "never show again" offer.
  static const int rejectionsBeforeOffer = 3;

  final PlannerRepository _repository;
  final MyRecipesRepository _recipes;
  final MealPlanGenerator _generator;
  final DateTime Function() _now;
  final String Function() _newId;
  final ErrorReporter? _onError;

  PlannerStatus _status = PlannerStatus.loading;
  PlannerDocument _doc = const PlannerDocument();
  int _revision = 0;
  PlannerProblem? _problem;

  List<MealSuggestion> _suggestions = const <MealSuggestion>[];
  final Map<String, int> _rejections = <String, int>{};
  final Map<String, Set<String>> _shownForSlot = <String, Set<String>>{};

  PlannerStatus get status => _status;
  PlannerDocument get document => _doc;

  /// Why the last change was not saved; cleared by the next successful one.
  PlannerProblem? get problem => _problem;

  /// True once the wizard has been completed.
  bool get hasConfig => _doc.config != null;

  /// The filters, or the starting ones before the wizard has been done.
  PlannerConfig get config => _doc.config ?? const PlannerConfig();

  List<MealSuggestion> get suggestions => _suggestions;
  List<WeeklyMenu> get weeklyMenus => _doc.weeklyMenus;

  /// The user's own recipes and favourites, each once: what the planner can choose from.
  List<Recipe> get availableRecipes {
    final Set<String> seen = <String>{};
    return <Recipe>[
      for (final Recipe r in <Recipe>[..._recipes.own.value, ..._recipes.favourites.value])
        if (seen.add(r.id)) r,
    ];
  }

  Recipe? recipeById(String id) {
    for (final Recipe r in availableRecipes) {
      if (r.id == id) return r;
    }
    return null;
  }

  // ── Loading ──────────────────────────────────────────────────────────────────

  /// Forgets the planner held in memory (sign-out, account deletion): the next [load] reads whoever signs in.
  void reset() {
    _doc = const PlannerDocument();
    _revision = 0;
    _suggestions = const <MealSuggestion>[];
    _rejections.clear();
    _shownForSlot.clear();
    lastAdded = const <PlanEntry>[];
    _problem = null;
    _status = PlannerStatus.signedOut;
    notifyListeners();
  }

  /// Reads the account's planner. Never throws; check [status].
  Future<void> load() async {
    _status = PlannerStatus.loading;
    notifyListeners();
    try {
      final PlannerSnapshot snapshot = await _repository.load();
      _doc = snapshot.document;
      _revision = snapshot.revision;
      _status = PlannerStatus.ready;
    } on PlannerSignInRequired {
      _status = PlannerStatus.signedOut;
    } on PlannerUnavailable {
      _status = PlannerStatus.unavailable;
    } catch (error, stack) {
      _report(error, stack, 'planner.load');
      _status = PlannerStatus.unavailable;
    }
    notifyListeners();
  }

  // ── Filters ──────────────────────────────────────────────────────────────────

  Future<bool> saveConfig(PlannerConfig next) => _commit(_doc.copyWith(config: next));

  // ── Suggestions ──────────────────────────────────────────────────────────────

  /// Suggests meals from the user's own recipes for [PlannerConfig.days] days from [start] (default:
  /// tomorrow). Instant and local.
  void generate({DateTime? start}) {
    final DateTime day = dateOnly(start ?? _now().add(const Duration(days: 1)));
    _rejections.clear();
    _shownForSlot.clear();
    _suggestions = _generator.generate(
      recipes: availableRecipes,
      config: config,
      start: day,
      favouriteIds: _favouriteIds,
      neverShow: _doc.excluded.keys.toSet(),
    );
    for (final MealSuggestion s in _suggestions) {
      if (s.recipe != null) _shownForSlot.putIfAbsent(s.slot, () => <String>{}).add(s.recipe!.id);
    }
    _problem = null;
    notifyListeners();
  }

  void clearSuggestions() {
    _suggestions = const <MealSuggestion>[];
    notifyListeners();
  }

  Set<String> get _favouriteIds => <String>{for (final Recipe r in _recipes.favourites.value) r.id};

  /// Turns away suggestion [index] and picks another for that day and meal, one it has not shown there
  /// this session. The third time a recipe is turned away it comes back as [RegenerateResult.askNeverShow].
  RegenerateResult regenerate(int index) {
    if (index < 0 || index >= _suggestions.length) return const RegenerateResult(RegenerateKind.empty);
    final MealSuggestion slot = _suggestions[index];
    final Recipe? turnedAway = slot.recipe;
    int count = 0;
    if (turnedAway != null) count = _rejections[turnedAway.id] = (_rejections[turnedAway.id] ?? 0) + 1;

    final Set<String> shown = _shownForSlot.putIfAbsent(slot.slot, () => <String>{});
    final Recipe? next = _generator.replacement(
      recipes: availableRecipes,
      config: config,
      slot: slot,
      alreadyShownForSlot: shown,
      plan: _suggestions,
      favouriteIds: _favouriteIds,
      neverShow: _doc.excluded.keys.toSet(),
    );
    final Recipe? offer = turnedAway != null && count >= rejectionsBeforeOffer ? turnedAway : null;
    if (next == null) {
      notifyListeners();
      return RegenerateResult(turnedAway == null ? RegenerateKind.empty : RegenerateKind.noOther, askNeverShow: offer);
    }
    shown.add(next.id);
    _suggestions = <MealSuggestion>[
      for (int i = 0; i < _suggestions.length; i++) i == index ? slot.withRecipe(next) : _suggestions[i],
    ];
    notifyListeners();
    return RegenerateResult(RegenerateKind.replaced, askNeverShow: offer);
  }

  /// "Never show this again": the recipe is saved to the excluded list, and any suggestion still showing it
  /// is changed.
  Future<bool> neverShow(Recipe recipe) async {
    final bool saved = await _commit(
      _doc.copyWith(excluded: <String, String>{..._doc.excluded, recipe.id: recipe.title}),
    );
    if (!saved) return false;
    for (int i = 0; i < _suggestions.length; i++) {
      if (_suggestions[i].recipe?.id == recipe.id) {
        final MealSuggestion slot = _suggestions[i];
        final Recipe? next = _generator.replacement(
          recipes: availableRecipes,
          config: config,
          slot: slot,
          alreadyShownForSlot: _shownForSlot[slot.slot] ?? <String>{},
          plan: _suggestions,
          favouriteIds: _favouriteIds,
          neverShow: _doc.excluded.keys.toSet(),
        );
        _suggestions = <MealSuggestion>[
          for (int j = 0; j < _suggestions.length; j++) j == i ? slot.withRecipe(next) : _suggestions[j],
        ];
        if (next != null) _shownForSlot.putIfAbsent(slot.slot, () => <String>{}).add(next.id);
      }
    }
    notifyListeners();
    return true;
  }

  Future<bool> allowAgain(String recipeId) =>
      _commit(_doc.copyWith(excluded: <String, String>{..._doc.excluded}..remove(recipeId)));

  // ── Accepting ────────────────────────────────────────────────────────────────

  /// "Mon 22, Tue 23 already have dinner planned": the days in the way if the suggestions were placed
  /// from [start]. Empty when nothing is.
  List<String> overlapsForSuggestions(DateTime start) => _overlaps(<(DateTime, MealType)>[
        for (final MealSuggestion s in _shifted(start))
          if (s.recipe != null) (s.date, s.meal)
      ]);

  /// Puts the suggestions on the calendar from [start], next to whatever is already planned (nothing is
  /// overwritten; a day can hold several meals). Slots with no recipe are skipped.
  Future<bool> acceptSuggestions(DateTime start) async {
    final List<PlanEntry> added = <PlanEntry>[
      for (final MealSuggestion s in _shifted(start))
        if (s.recipe != null)
          PlanEntry(
            id: _newId(),
            date: dateKey(s.date),
            meal: s.meal,
            recipeId: s.recipe!.id,
            title: s.recipe!.title,
            servings: config.people,
          ),
    ];
    if (added.isEmpty) return false;
    final bool saved = await _commit(_doc.copyWith(entries: <PlanEntry>[..._doc.entries, ...added]));
    if (saved) {
      lastAdded = added;
      _suggestions = const <MealSuggestion>[];
      notifyListeners();
    }
    return saved;
  }

  /// The entries the last accept / weekly menu use added, for "add to shopping list" to offer.
  List<PlanEntry> lastAdded = const <PlanEntry>[];

  List<MealSuggestion> _shifted(DateTime start) {
    if (_suggestions.isEmpty) return const <MealSuggestion>[];
    final DateTime first = _suggestions.first.date;
    final int delta = dateOnly(start).difference(DateTime(first.year, first.month, first.day)).inDays;
    return <MealSuggestion>[
      for (final MealSuggestion s in _suggestions)
        MealSuggestion(date: DateTime(s.date.year, s.date.month, s.date.day + delta), meal: s.meal, recipe: s.recipe),
    ];
  }

  List<String> _overlaps(List<(DateTime, MealType)> wanted) {
    final Map<MealType, List<DateTime>> clashes = <MealType, List<DateTime>>{};
    for (final (DateTime day, MealType meal) in wanted) {
      final bool taken = _doc.entries.any((PlanEntry e) => e.date == dateKey(day) && e.meal == meal);
      if (taken) clashes.putIfAbsent(meal, () => <DateTime>[]).add(day);
    }
    return <String>[
      for (final MealType meal in MealType.values)
        if (clashes[meal] != null)
          '${clashes[meal]!.map(dayLabel).join(', ')} already ${clashes[meal]!.length == 1 ? 'has' : 'have'} '
              '${meal.name} planned',
    ];
  }

  // ── The calendar ─────────────────────────────────────────────────────────────

  List<PlanEntry> entriesOn(DateTime day) => <PlanEntry>[
        for (final PlanEntry e in _doc.entries)
          if (e.date == dateKey(day)) e,
      ];

  List<PlanEntry> entriesBetween(DateTime first, DateTime last) {
    final String a = dateKey(first);
    final String b = dateKey(last);
    return <PlanEntry>[
      for (final PlanEntry e in _doc.entries)
        if (e.date.compareTo(a) >= 0 && e.date.compareTo(b) <= 0) e,
    ];
  }

  Future<bool> addDish(DateTime day, MealType meal, Recipe recipe, int servings) {
    final PlanEntry entry = PlanEntry(
      id: _newId(),
      date: dateKey(day),
      meal: meal,
      recipeId: recipe.id,
      title: recipe.title,
      servings: servings.clamp(1, 24),
    );
    return _commit(_doc.copyWith(entries: <PlanEntry>[..._doc.entries, entry]));
  }

  Future<bool> removeEntry(String entryId) => _commit(_doc.copyWith(entries: <PlanEntry>[
        for (final PlanEntry e in _doc.entries)
          if (e.id != entryId) e
      ]));

  // ── Weekly menus ─────────────────────────────────────────────────────────────

  /// Saves the seven days from [weekStart] as a weekly menu to use again.
  Future<bool> saveWeeklyMenu(String name, DateTime weekStart) {
    final DateTime first = dateOnly(weekStart);
    final List<WeeklyMenuEntry> entries = <WeeklyMenuEntry>[
      for (final PlanEntry e in entriesBetween(first, DateTime(first.year, first.month, first.day + 6)))
        WeeklyMenuEntry(
          dayOffset: parseDateKey(e.date)!.difference(first).inDays,
          meal: e.meal,
          recipeId: e.recipeId,
          title: e.title,
          servings: e.servings,
        ),
    ];
    if (entries.isEmpty) return Future<bool>.value(false);
    final String clean = name.trim().isEmpty ? 'Weekly menu' : name.trim();
    final WeeklyMenu menu =
        WeeklyMenu(id: _newId(), name: clean.length > 60 ? clean.substring(0, 60) : clean, entries: entries);
    return _commit(_doc.copyWith(weeklyMenus: <WeeklyMenu>[..._doc.weeklyMenus, menu]));
  }

  Future<bool> deleteWeeklyMenu(String id) => _commit(
        _doc.copyWith(weeklyMenus: <WeeklyMenu>[
          for (final WeeklyMenu m in _doc.weeklyMenus)
            if (m.id != id) m
        ]),
      );

  List<String> overlapsForMenu(WeeklyMenu menu, DateTime start) {
    final DateTime first = dateOnly(start);
    return _overlaps(<(DateTime, MealType)>[
      for (final WeeklyMenuEntry e in menu.entries)
        (DateTime(first.year, first.month, first.day + e.dayOffset), e.meal),
    ]);
  }

  /// Puts a weekly menu on the calendar from [start], next to whatever is already planned.
  Future<bool> useWeeklyMenu(WeeklyMenu menu, DateTime start) async {
    final DateTime first = dateOnly(start);
    final List<PlanEntry> added = <PlanEntry>[
      for (final WeeklyMenuEntry e in menu.entries)
        PlanEntry(
          id: _newId(),
          date: dateKey(DateTime(first.year, first.month, first.day + e.dayOffset)),
          meal: e.meal,
          recipeId: e.recipeId,
          title: e.title,
          servings: e.servings,
        ),
    ];
    if (added.isEmpty) return false;
    final bool saved = await _commit(_doc.copyWith(entries: <PlanEntry>[..._doc.entries, ...added]));
    if (saved) {
      lastAdded = added;
      notifyListeners();
    }
    return saved;
  }

  // ── Saving ───────────────────────────────────────────────────────────────────

  Future<bool> _commit(PlannerDocument next) async {
    try {
      _revision = await _repository.save(next, _revision);
      _doc = next;
      _problem = null;
      notifyListeners();
      return true;
    } on PlannerConflict {
      // Another device saved first: read its version so nothing is silently overwritten.
      await _reloadQuietly();
      _problem = PlannerProblem.changedElsewhere;
    } on PlannerSignInRequired {
      _problem = PlannerProblem.signedOut;
      _status = PlannerStatus.signedOut;
    } on PlannerUnavailable {
      _problem = PlannerProblem.offline;
    } catch (error, stack) {
      _report(error, stack, 'planner.save');
      _problem = PlannerProblem.offline;
    }
    notifyListeners();
    return false;
  }

  Future<void> _reloadQuietly() async {
    try {
      final PlannerSnapshot snapshot = await _repository.load();
      _doc = snapshot.document;
      _revision = snapshot.revision;
    } catch (_) {
      // Could not read it either; the next load will.
    }
  }

  void _report(Object error, StackTrace stack, String area) => _onError?.call(error, stack, area);
}

/// Why a change was not saved.
enum PlannerProblem {
  /// No connection or the server is having trouble: try again.
  offline,

  /// Another device changed the planner first; its version has been loaded.
  changedElsewhere,

  /// The session ended: sign in again.
  signedOut,
}

const List<String> _weekdays = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Mon 22".
String dayLabel(DateTime day) => '${_weekdays[day.weekday - 1]} ${day.day}';
