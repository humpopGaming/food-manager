import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/recipe_detail_page.dart';
import 'package:food_manager/pages/recipe_to_list_sheet.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/recipe_to_list_service.dart';
import 'package:food_manager/services/settings_service.dart';

// "Add to shopping list" on a recipe (#76, P4e): the checklist sheet, which list, and what it says after.

ShoppingList _list(String id, String name, {String? household}) => ShoppingList(
      id: id,
      name: name,
      displayOrder: 0,
      categoryOrder: const <String>[],
      items: const [],
      householdId: household,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

/// A scripted service: the real rules are tested in recipe_to_list_service_test.dart.
class _FakeService extends RecipeToListService {
  _FakeService(this.lists)
      : super(
          lists: () async => <ShoppingList>[],
          categories: () async => [],
          categorise: (String n, c) async => '',
          repositoryFor: (ShoppingList l) => throw UnimplementedError(),
          voiceHouseholdId: () => null,
          settings: SettingsService(),
        );

  List<ShoppingList> lists;
  String? chosenId;
  Set<String> onListNames = <String>{};
  RecipeListResult? nextResult;
  final List<int> plannedServings = <int>[];
  final List<String> planListIds = <String>[];
  final List<List<String>> added = <List<String>>[];
  final List<String> remembered = <String>[];

  @override
  Future<RecipeListChoice> chooseList() async => RecipeListChoice(
        lists: lists,
        chosen: chosenId == null ? null : lists.firstWhere((ShoppingList l) => l.id == chosenId),
      );

  @override
  Future<void> rememberChoice(String listId) async {
    remembered.add(listId);
    chosenId = listId;
  }

  @override
  List<RecipeListLine> plan(ShoppingList list, Recipe recipe, int servings) {
    plannedServings.add(servings);
    planListIds.add(list.id);
    return <RecipeListLine>[
      for (final RecipeIngredient i in recipe.ingredients)
        RecipeListLine(
          name: i.name[0].toUpperCase() + i.name.substring(1),
          amount: i.amountText(fromServings: recipe.servings, toServings: servings).isEmpty
              ? null
              : i.amountText(fromServings: recipe.servings, toServings: servings),
          alreadyOnList: onListNames.contains(i.name),
        ),
    ];
  }

  List<RecipeListLine> plannedMany = <RecipeListLine>[];
  int planManyCalls = 0;

  @override
  List<RecipeListLine> planMany(ShoppingList list, List<PlannedMeal> meals) {
    planManyCalls++;
    return plannedMany;
  }

  @override
  Future<RecipeListResult> add(ShoppingList list, List<RecipeListLine> lines) async {
    final RecipeListResult? result = nextResult;
    if (result != null && result.failed) {
      nextResult = null;
      return result;
    }
    added.add(<String>[
      for (final RecipeListLine l in lines)
        if (!l.alreadyOnList) l.name
    ]);
    return result ?? RecipeListResult.added(added: added.last.length, alreadyThere: 0);
  }
}

void main() {
  const Recipe recipe = Recipe(
    id: 'r1',
    title: 'Lemon chicken',
    servings: 4,
    ingredients: <RecipeIngredient>[
      RecipeIngredient(quantity: 800, unit: 'g', name: 'chicken thighs'),
      RecipeIngredient(quantity: 2, name: 'lemons'),
      RecipeIngredient(name: 'salt'),
    ],
  );

  late _FakeService service;

  setUp(() {
    service = _FakeService(<ShoppingList>[_list('a', 'Weekly shop')])..chosenId = 'a';
  });

  Future<void> pump(WidgetTester tester, {RecipeToListService? withService, int servings = 4}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: RecipeDetailPage(
        recipe: recipe,
        initialServings: servings,
        openUrl: (Uri u) async => true,
        myRecipes: InMemoryMyRecipesRepository(),
        directions: FakeDirectionsFetcher(),
        recipeToList: withService ?? service,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('recipe-add-to-list')));
    await tester.tap(find.byKey(const Key('recipe-add-to-list')));
    await tester.pumpAndSettle();
  }

  testWidgets('a recipe has the button only when the app can add to a list', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('recipe-add-to-list')), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      home: RecipeDetailPage(
        recipe: recipe,
        initialServings: 4,
        openUrl: (Uri u) async => true,
        myRecipes: InMemoryMyRecipesRepository(),
        directions: FakeDirectionsFetcher(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipe-add-to-list')), findsNothing);
  });

  testWidgets('the checklist has every ingredient ticked, with its amount, and the list it goes to', (tester) async {
    await pump(tester);
    await openSheet(tester);

    expect(find.text('Add to shopping list'), findsNWidgets(2), reason: 'the button and the sheet title');
    expect(find.text('Adding to Weekly shop'), findsOneWidget);
    for (int i = 0; i < 3; i++) {
      expect(tester.widget<CheckboxListTile>(find.byKey(Key('recipe-line-$i'))).value, isTrue);
    }
    final Finder chicken = find.byKey(const Key('recipe-line-0'));
    expect(find.descendant(of: chicken, matching: find.text('Chicken thighs')), findsOneWidget);
    expect(find.descendant(of: chicken, matching: find.text('800 g')), findsOneWidget);
    expect(find.text('Add 3 items'), findsOneWidget);
    expect(find.byKey(const Key('recipe-list-change')), findsNothing, reason: 'only one list to choose');
  });

  testWidgets('the amounts are the ones shown on the page, scaled', (tester) async {
    await pump(tester, servings: 8);
    await openSheet(tester);

    expect(service.plannedServings.last, 8);
    expect(find.descendant(of: find.byKey(const Key('recipe-line-0')), matching: find.text('1.6 kg')), findsOneWidget);
  });

  testWidgets('an Item already on the list is shown, left off and explained', (tester) async {
    service.onListNames = <String>{'lemons'};
    await pump(tester);
    await openSheet(tester);

    final CheckboxListTile lemons = tester.widget<CheckboxListTile>(find.byKey(const Key('recipe-line-1')));
    expect(lemons.value, isFalse);
    expect(lemons.onChanged, isNull);
    expect(find.text('Already on your list'), findsOneWidget);
    expect(find.text('Add 2 items'), findsOneWidget);
  });

  testWidgets('unticking an ingredient leaves it off, and Add sends only the rest, then says so', (tester) async {
    await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const Key('recipe-line-2')));
    await tester.pumpAndSettle();
    expect(find.text('Add 2 items'), findsOneWidget);

    await tester.tap(find.byKey(const Key('recipe-add-confirm')));
    await tester.pumpAndSettle();

    expect(service.added.single, <String>['Chicken thighs', 'Lemons']);
    expect(find.byKey(const Key('recipe-add-confirm')), findsNothing, reason: 'the sheet closes');
    expect(find.text('Added 2 items to Weekly shop'), findsOneWidget);
  });

  testWidgets('some already there: the message says how many', (tester) async {
    service.nextResult = const RecipeListResult.added(added: 2, alreadyThere: 1);
    await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const Key('recipe-add-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('Added 2 items to Weekly shop. 1 was already on it.'), findsOneWidget);
  });

  testWidgets('when everything is already on the list there is nothing to add', (tester) async {
    service.onListNames = <String>{'chicken thighs', 'lemons', 'salt'};
    await pump(tester);
    await openSheet(tester);

    expect(find.text('Nothing to add'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('recipe-add-confirm'))).onPressed, isNull);
  });

  testWidgets('a failed add says nothing was changed and can be tried again', (tester) async {
    service.nextResult = const RecipeListResult.failed();
    await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const Key('recipe-add-confirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('recipe-to-list-failed')), findsOneWidget);
    expect(find.textContaining('nothing was changed'), findsOneWidget);
    expect(find.byKey(const Key('recipe-add-confirm')), findsOneWidget, reason: 'still open to try again');

    await tester.tap(find.byKey(const Key('recipe-add-confirm')));
    await tester.pumpAndSettle();
    expect(service.added, hasLength(1));
    expect(find.text('Added 3 items to Weekly shop'), findsOneWidget);
  });

  group('which list', () {
    setUp(() {
      service = _FakeService(<ShoppingList>[_list('a', 'Weekly shop'), _list('b', 'Party', household: 'h1')]);
    });

    testWidgets('with several lists and no choice yet, it asks first, and remembers the answer', (tester) async {
      await pump(tester);
      await openSheet(tester);

      expect(find.text('Which list should recipes go to?'), findsOneWidget);
      expect(find.byKey(const Key('recipe-line-0')), findsNothing, reason: 'nothing to add until a list is chosen');

      await tester.tap(find.byKey(const Key('recipe-list-option-b')));
      await tester.pumpAndSettle();

      expect(service.remembered, <String>['b']);
      expect(find.text('Adding to Party'), findsOneWidget);
      expect(find.byKey(const Key('recipe-line-0')), findsOneWidget);
      expect(find.byKey(const Key('recipe-list-change')), findsOneWidget);
    });

    testWidgets('Change picks another list, re-checks it and remembers it', (tester) async {
      service.chosenId = 'a';
      await pump(tester);
      await openSheet(tester);
      expect(find.text('Adding to Weekly shop'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-list-change')));
      await tester.pumpAndSettle();
      expect(find.text('Choose a list'), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipe-list-option-b')));
      await tester.pumpAndSettle();

      expect(find.text('Adding to Party'), findsOneWidget);
      expect(service.planListIds.last, 'b');
      expect(service.remembered, <String>['b']);
    });

    testWidgets('adding goes to the list that was chosen', (tester) async {
      service.chosenId = 'b';
      await pump(tester);
      await openSheet(tester);
      await tester.tap(find.byKey(const Key('recipe-add-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('Added 3 items to Party'), findsOneWidget);
    });
  });

  testWidgets('with no list at all it says so plainly', (tester) async {
    service = _FakeService(<ShoppingList>[]);
    await pump(tester);
    await openSheet(tester);

    expect(find.textContaining("don't have a shopping list yet"), findsOneWidget);
    expect(find.byKey(const Key('recipe-add-confirm')), findsNothing);
  });

  group('adding a whole plan', () {
    Future<RecipeToListDone?> openPlanSheet(WidgetTester tester) async {
      RecipeToListDone? done;
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  done = await showPlanToListSheet(
                    context,
                    service: service,
                    meals: <PlannedMeal>[(recipe: recipe, servings: 4)],
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return done;
    }

    testWidgets('shows the summed lines, and says which are already on the list and will be updated', (tester) async {
      service.plannedMany = const <RecipeListLine>[
        RecipeListLine(name: 'Chicken', amount: '3 kg', alreadyOnList: false, quantity: 3, unit: 'kg'),
        RecipeListLine(name: 'Bananas', amount: '6', alreadyOnList: false, updatesExisting: true, quantity: 6),
        RecipeListLine(name: 'Salt', amount: null, alreadyOnList: true),
      ];
      await openPlanSheet(tester);

      expect(service.planManyCalls, 1);
      expect(find.text('3 kg'), findsOneWidget);
      expect(find.text('6 · adds to what is on your list'), findsOneWidget);
      expect(find.text('Already on your list'), findsOneWidget);
      expect(find.byKey(const Key('recipe-to-list-updates')), findsOneWidget);
      expect(find.text('Amounts already on your list will be updated.'), findsOneWidget);
      expect(find.text('Add 2 items'), findsOneWidget);
    });

    testWidgets('without anything to update there is no update notice', (tester) async {
      service.plannedMany = const <RecipeListLine>[
        RecipeListLine(name: 'Chicken', amount: '3 kg', alreadyOnList: false, quantity: 3, unit: 'kg'),
      ];
      await openPlanSheet(tester);

      expect(find.byKey(const Key('recipe-to-list-updates')), findsNothing);
    });

    testWidgets('adding hands every ticked line to the service, then closes with what was done', (tester) async {
      service.plannedMany = const <RecipeListLine>[
        RecipeListLine(name: 'Chicken', amount: '3 kg', alreadyOnList: false, quantity: 3, unit: 'kg'),
        RecipeListLine(name: 'Bananas', amount: '6', alreadyOnList: false, updatesExisting: true, quantity: 6),
      ];
      service.nextResult = const RecipeListResult.added(added: 1, alreadyThere: 0, updated: 1);
      await openPlanSheet(tester);
      await tester.tap(find.byKey(const Key('recipe-line-0')));
      await tester.pump();
      expect(find.text('Add 1 item'), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipe-add-confirm')));
      await tester.pumpAndSettle();

      expect(service.added.single, <String>['Bananas']);
      expect(find.byKey(const Key('recipe-add-confirm')), findsNothing);
    });
  });

  group('what the user is told afterwards', () {
    String say(int added, int updated, int already) => listResultMessage(
          RecipeToListDone(
            listName: 'My List',
            result: RecipeListResult.added(added: added, updated: updated, alreadyThere: already),
          ),
        );

    test('each case reads naturally', () {
      expect(say(3, 0, 0), 'Added 3 items to My List');
      expect(say(1, 0, 0), 'Added 1 item to My List');
      expect(say(3, 0, 1), 'Added 3 items to My List. 1 was already on it.');
      expect(say(3, 2, 0), 'Added 3 items to My List and updated 2');
      expect(say(0, 2, 0), 'Updated 2 items on My List');
      expect(say(0, 1, 0), 'Updated 1 item on My List');
      expect(say(3, 2, 2), 'Added 3 items to My List and updated 2. 2 were already on it.');
      expect(say(0, 0, 0), 'Everything was already on My List');
    });
  });
}
