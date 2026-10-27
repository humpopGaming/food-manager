import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/meal_plan.dart';

void main() {
  group('dates', () {
    test('a day is written and read back without a time zone', () {
      expect(dateKey(DateTime(2026, 1, 5, 23, 59)), '2026-01-05');
      expect(parseDateKey('2026-01-05'), DateTime(2026, 1, 5));
    });

    test('anything that is not a real day is refused', () {
      for (final Object? bad in <Object?>['2026-13-01', '2026-02-30', '26-01-05', '2026/01/05', '', null, 5]) {
        expect(parseDateKey(bad), isNull, reason: '$bad');
      }
    });
  });

  group('config', () {
    test('round trips', () {
      const PlannerConfig c = PlannerConfig(
        meals: <MealType>{MealType.lunch, MealType.breakfast},
        days: 5,
        people: 4,
        style: 'quick',
        intolerances: <String>{'vegan', 'gluten-free'},
        excluded: <String>['onion', 'goat cheese'],
      );

      final PlannerConfig back = PlannerConfig.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, Object?>);

      expect(back.orderedMeals, <MealType>[MealType.breakfast, MealType.lunch]);
      expect(back.days, 5);
      expect(back.people, 4);
      expect(back.style, 'quick');
      expect(back.intolerances, <String>{'vegan', 'gluten-free'});
      expect(back.excluded, <String>['onion', 'goat cheese']);
    });

    test('a damaged config falls back to sensible values', () {
      final PlannerConfig c = PlannerConfig.fromJson(<String, Object?>{
        'meals': <Object?>['elevenses', 3],
        'days': 900,
        'people': 0,
        'intolerances': 'nope',
        'excluded': <Object?>['ok', 5],
      });

      expect(c.meals, <MealType>{MealType.dinner});
      expect(c.days, PlannerConfig.maxDays);
      expect(c.people, 1);
      expect(c.intolerances, isEmpty);
      expect(c.excluded, <String>['ok']);
    });

    test('copyWith can clear the style', () {
      expect(const PlannerConfig(style: 'quick').copyWith(style: null).style, isNull);
      expect(const PlannerConfig(style: 'quick').copyWith(days: 3).style, 'quick');
    });
  });

  group('document', () {
    test('round trips', () {
      const PlannerDocument doc = PlannerDocument(
        config: PlannerConfig(days: 3),
        entries: <PlanEntry>[
          PlanEntry(id: 'e1', date: '2026-10-22', meal: MealType.dinner, recipeId: 'r1', title: 'Soup', servings: 4),
        ],
        weeklyMenus: <WeeklyMenu>[
          WeeklyMenu(id: 'm1', name: 'Usual week', entries: <WeeklyMenuEntry>[
            WeeklyMenuEntry(dayOffset: 2, meal: MealType.lunch, recipeId: 'r2', title: 'Salad', servings: 2),
          ]),
        ],
        excluded: <String, String>{'r9': 'Liver'},
      );

      final PlannerDocument back = PlannerDocument.fromJson(jsonDecode(jsonEncode(doc.toJson())));

      expect(back.config!.days, 3);
      expect(back.entries.single.title, 'Soup');
      expect(back.entries.single.meal, MealType.dinner);
      expect(back.weeklyMenus.single.entries.single.dayOffset, 2);
      expect(back.excluded, <String, String>{'r9': 'Liver'});
    });

    test('a damaged document still opens, keeping whatever can be read', () {
      final PlannerDocument back = PlannerDocument.fromJson(<String, Object?>{
        'config': 'nope',
        'entries': <Object?>[
          <String, Object?>{
            'id': 'ok',
            'date': '2026-10-22',
            'meal': 'lunch',
            'recipeId': 'r1',
            'title': 'A',
            'servings': 2
          },
          <String, Object?>{'id': 'badDate', 'date': '2026-99-99', 'meal': 'lunch', 'recipeId': 'r1'},
          <String, Object?>{'id': 'badMeal', 'date': '2026-10-22', 'meal': 'brunch', 'recipeId': 'r1'},
          'junk',
          null,
        ],
        'weeklyMenus': <Object?>[
          <String, Object?>{
            'id': 'm',
            'entries': <Object?>[
              <String, Object?>{'dayOffset': 9, 'meal': 'lunch', 'recipeId': 'r'},
              <String, Object?>{'dayOffset': 1, 'meal': 'lunch', 'recipeId': 'r'},
            ],
          },
          5,
        ],
        'excluded': <Object?>[1, 2],
      });

      expect(back.config, isNull);
      expect(back.entries.map((PlanEntry e) => e.id), <String>['ok']);
      expect(back.weeklyMenus.single.entries, hasLength(1));
      expect(back.excluded, isEmpty);
    });

    test('anything that is not an object is an empty planner', () {
      for (final Object? junk in <Object?>[null, 5, 'x', <Object?>[]]) {
        final PlannerDocument d = PlannerDocument.fromJson(junk);
        expect(d.config, isNull);
        expect(d.entries, isEmpty);
      }
    });
  });
}
