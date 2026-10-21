/// The Meal Planner's data (#75): the user's filters, the meals planned on dates, weekly menus and the
/// recipes they never want suggested. It is one document kept on their account. Everything refers to
/// the user's own recipes by id (with the title as it was, so a row still reads if the recipe is
/// removed later).
library;

enum MealType {
  breakfast('Breakfast'),
  lunch('Lunch'),
  dinner('Dinner');

  const MealType(this.label);

  final String label;

  static MealType? parse(Object? value) {
    for (final MealType t in MealType.values) {
      if (t.name == value) return t;
    }
    return null;
  }
}

/// The calendar day a meal is on, as "2026-10-22". Dates are plain days, with no time zone to go wrong.
String dateKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

DateTime? parseDateKey(Object? value) {
  if (value is! String) return null;
  final RegExpMatch? m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (m == null) return null;
  final DateTime day = DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  return dateKey(day) == value ? day : null;
}

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// A stored list, or an empty one when it is missing or the wrong type.
List<Object?> _list(Object? value) => value is List ? value.cast<Object?>() : const <Object?>[];

/// The wizard's answers, kept as the planner's filters.
class PlannerConfig {
  const PlannerConfig({
    this.meals = const <MealType>{MealType.dinner},
    this.days = 7,
    this.people = 2,
    this.style,
    this.intolerances = const <String>{},
    this.excluded = const <String>[],
  });

  static const int maxDays = 14;
  static const int maxPeople = 12;

  /// Diet tags a recipe must carry (never guessed from its ingredients).
  static const List<String> intoleranceOptions = <String>['gluten-free', 'dairy-free', 'vegetarian', 'vegan'];

  /// Which meals to plan, in the order breakfast, lunch, dinner.
  final Set<MealType> meals;
  final int days;
  final int people;

  /// Null = any recipe; `favourites`; `quick` (30 minutes or less in total); or a tag from the user's own recipes.
  final String? style;
  final Set<String> intolerances;

  /// Foods to leave out: a recipe with any of these words in its name or ingredients is not suggested.
  final List<String> excluded;

  PlannerConfig copyWith({
    Set<MealType>? meals,
    int? days,
    int? people,
    Object? style = _keep,
    Set<String>? intolerances,
    List<String>? excluded,
  }) =>
      PlannerConfig(
        meals: meals ?? this.meals,
        days: days ?? this.days,
        people: people ?? this.people,
        style: identical(style, _keep) ? this.style : style as String?,
        intolerances: intolerances ?? this.intolerances,
        excluded: excluded ?? this.excluded,
      );

  static const Object _keep = Object();

  /// The selected meals in day order.
  List<MealType> get orderedMeals => <MealType>[
        for (final MealType t in MealType.values)
          if (meals.contains(t)) t
      ];

  Map<String, Object?> toJson() => <String, Object?>{
        'meals': orderedMeals.map((MealType t) => t.name).toList(),
        'days': days,
        'people': people,
        if (style != null) 'style': style,
        'intolerances': intolerances.toList()..sort(),
        'excluded': excluded,
      };

  factory PlannerConfig.fromJson(Map<String, Object?> json) {
    final Set<MealType> meals = <MealType>{
      for (final Object? m in _list(json['meals']))
        if (MealType.parse(m) != null) MealType.parse(m)!,
    };
    return PlannerConfig(
      meals: meals.isEmpty ? const <MealType>{MealType.dinner} : meals,
      days: ((json['days'] as num?)?.toInt() ?? 7).clamp(1, maxDays),
      people: ((json['people'] as num?)?.toInt() ?? 2).clamp(1, maxPeople),
      style: json['style'] as String?,
      intolerances: <String>{
        for (final Object? s in _list(json['intolerances']))
          if (s is String) s
      },
      excluded: <String>[
        for (final Object? s in _list(json['excluded']))
          if (s is String) s
      ],
    );
  }
}

/// One meal on one day.
class PlanEntry {
  const PlanEntry({
    required this.id,
    required this.date,
    required this.meal,
    required this.recipeId,
    required this.title,
    required this.servings,
  });

  final String id;

  /// A [dateKey].
  final String date;
  final MealType meal;
  final String recipeId;
  final String title;
  final int servings;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'date': date,
        'meal': meal.name,
        'recipeId': recipeId,
        'title': title,
        'servings': servings,
      };

  /// Null when the stored entry cannot be read (so one bad entry does not lose the rest).
  static PlanEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<Object?, Object?> j = raw;
    final MealType? meal = MealType.parse(j['meal']);
    if (j['id'] is! String || parseDateKey(j['date']) == null || meal == null || j['recipeId'] is! String) return null;
    return PlanEntry(
      id: j['id']! as String,
      date: j['date']! as String,
      meal: meal,
      recipeId: j['recipeId']! as String,
      title: (j['title'] as String?) ?? '',
      servings: ((j['servings'] as num?)?.toInt() ?? 2).clamp(1, 24),
    );
  }
}

/// A meal in a weekly menu: which day of the week (0 = the first day of the saved week).
class WeeklyMenuEntry {
  const WeeklyMenuEntry({
    required this.dayOffset,
    required this.meal,
    required this.recipeId,
    required this.title,
    required this.servings,
  });

  final int dayOffset;
  final MealType meal;
  final String recipeId;
  final String title;
  final int servings;

  Map<String, Object?> toJson() => <String, Object?>{
        'dayOffset': dayOffset,
        'meal': meal.name,
        'recipeId': recipeId,
        'title': title,
        'servings': servings,
      };

  static WeeklyMenuEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final MealType? meal = MealType.parse(raw['meal']);
    final int? offset = (raw['dayOffset'] as num?)?.toInt();
    if (meal == null || offset == null || offset < 0 || offset > 6 || raw['recipeId'] is! String) return null;
    return WeeklyMenuEntry(
      dayOffset: offset,
      meal: meal,
      recipeId: raw['recipeId']! as String,
      title: (raw['title'] as String?) ?? '',
      servings: ((raw['servings'] as num?)?.toInt() ?? 2).clamp(1, 24),
    );
  }
}

/// A planned week saved to use again.
class WeeklyMenu {
  const WeeklyMenu({required this.id, required this.name, required this.entries});

  final String id;
  final String name;
  final List<WeeklyMenuEntry> entries;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'entries': entries.map((WeeklyMenuEntry e) => e.toJson()).toList(),
      };

  static WeeklyMenu? tryFromJson(Object? raw) {
    if (raw is! Map || raw['id'] is! String) return null;
    return WeeklyMenu(
      id: raw['id']! as String,
      name: (raw['name'] as String?) ?? 'Weekly menu',
      entries: <WeeklyMenuEntry>[
        for (final Object? e in _list(raw['entries']))
          if (WeeklyMenuEntry.tryFromJson(e) != null) WeeklyMenuEntry.tryFromJson(e)!,
      ],
    );
  }
}

/// The whole planner for an account.
class PlannerDocument {
  const PlannerDocument({
    this.config,
    this.entries = const <PlanEntry>[],
    this.weeklyMenus = const <WeeklyMenu>[],
    this.excluded = const <String, String>{},
  });

  /// Null until the wizard has been completed once.
  final PlannerConfig? config;
  final List<PlanEntry> entries;
  final List<WeeklyMenu> weeklyMenus;

  /// Recipes never to suggest: id -> title.
  final Map<String, String> excluded;

  PlannerDocument copyWith({
    PlannerConfig? config,
    List<PlanEntry>? entries,
    List<WeeklyMenu>? weeklyMenus,
    Map<String, String>? excluded,
  }) =>
      PlannerDocument(
        config: config ?? this.config,
        entries: entries ?? this.entries,
        weeklyMenus: weeklyMenus ?? this.weeklyMenus,
        excluded: excluded ?? this.excluded,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (config != null) 'config': config!.toJson(),
        'entries': entries.map((PlanEntry e) => e.toJson()).toList(),
        'weeklyMenus': weeklyMenus.map((WeeklyMenu m) => m.toJson()).toList(),
        'excluded': excluded,
      };

  /// Never throws: whatever cannot be read is left out, so a damaged document still opens.
  factory PlannerDocument.fromJson(Object? raw) {
    if (raw is! Map) return const PlannerDocument();
    final Object? config = raw['config'];
    final Object? excluded = raw['excluded'];
    return PlannerDocument(
      config: config is Map ? PlannerConfig.fromJson(config.cast<String, Object?>()) : null,
      entries: <PlanEntry>[
        for (final Object? e in _list(raw['entries']))
          if (PlanEntry.tryFromJson(e) != null) PlanEntry.tryFromJson(e)!,
      ],
      weeklyMenus: <WeeklyMenu>[
        for (final Object? m in _list(raw['weeklyMenus']))
          if (WeeklyMenu.tryFromJson(m) != null) WeeklyMenu.tryFromJson(m)!,
      ],
      excluded: excluded is Map
          ? <String, String>{
              for (final MapEntry<Object?, Object?> e in excluded.entries)
                if (e.key is String) e.key! as String: '${e.value ?? ''}',
            }
          : const <String, String>{},
    );
  }
}
