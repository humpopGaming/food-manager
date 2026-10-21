import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/category_repository.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/recipe_to_list_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import '../test_support.dart';

const Recipe _recipe = Recipe(
  id: 'r1',
  title: 'Lemon chicken',
  servings: 4,
  ingredients: <RecipeIngredient>[
    RecipeIngredient(quantity: 800, unit: 'g', name: 'chicken thighs'),
    RecipeIngredient(quantity: 2, name: 'lemons'),
    RecipeIngredient(name: 'salt'),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ListRepository listRepository;
  late CategoryRepository categoryRepository;
  late SettingsService settings;
  late String? voiceHousehold;
  late Object? categoriseError;
  late List<String> categorised;
  late List<String> syncedAdds;
  late List<String> reported;
  late RecipeToListService service;

  setUp(() async {
    await createTempDocumentsDir();
    listRepository = ListRepository();
    categoryRepository = CategoryRepository(listRepository);
    settings = SettingsService();
    voiceHousehold = null;
    categoriseError = null;
    categorised = <String>[];
    syncedAdds = <String>[];
    reported = <String>[];
    service = RecipeToListService(
      lists: listRepository.getAllOrdered,
      categories: categoryRepository.getAll,
      categorise: (String name, List<Category> categories) async {
        if (categoriseError != null) throw categoriseError!;
        categorised.add(name);
        return categories.first.id;
      },
      repositoryFor: (ShoppingList list) {
        final ShoppingListRepository repo = ShoppingListRepository(listId: list.id, listRepository: listRepository);
        if (list.householdId != null) repo.onLocalAdd = (ShoppingItem item) => syncedAdds.add(item.name);
        return repo;
      },
      voiceHouseholdId: () => voiceHousehold,
      settings: settings,
      onError: (Object e, StackTrace? s, String area) => reported.add(area),
    );
  });

  Future<ShoppingList> first() async => (await listRepository.getAllOrdered()).first;

  Future<ShoppingItem> addItem(ShoppingList list, String name, {bool purchased = false, bool struck = false}) {
    final DateTime now = DateTime.now().toUtc();
    return ShoppingListRepository(listId: list.id, listRepository: listRepository).add(ShoppingItem(
      id: '',
      name: name,
      categoryId: 'x',
      isPurchased: purchased,
      isStruck: struck,
      createdAt: now,
      updatedAt: now,
    ));
  }

  group('which list', () {
    test('the only list is used', () async {
      final RecipeListChoice choice = await service.chooseList();

      expect(choice.lists, hasLength(1));
      expect(choice.chosen!.id, choice.lists.single.id);
    });

    test('with several lists and nothing chosen it asks', () async {
      await listRepository.create('Weekly shop');

      final RecipeListChoice choice = await service.chooseList();

      expect(choice.lists, hasLength(2));
      expect(choice.chosen, isNull);
    });

    test('the list connected to Alexa is used when there are several', () async {
      final ShoppingList voice = await listRepository.create('Alexa list');
      await listRepository.setHouseholdId(voice.id, 'house-1', 'device-1');
      voiceHousehold = 'house-1';

      final RecipeListChoice choice = await service.chooseList();

      expect(choice.chosen!.name, 'Alexa list');
    });

    test('a list the user chose is remembered and wins over the Alexa list', () async {
      final ShoppingList voice = await listRepository.create('Alexa list');
      await listRepository.setHouseholdId(voice.id, 'house-1', 'device-1');
      voiceHousehold = 'house-1';
      final ShoppingList mine = await listRepository.create('Weekly shop');

      await service.rememberChoice(mine.id);

      expect((await service.chooseList()).chosen!.name, 'Weekly shop');
    });

    test('a remembered list that has been deleted falls back to the rules', () async {
      final ShoppingList gone = await listRepository.create('Gone');
      await service.rememberChoice(gone.id);
      await listRepository.delete(gone.id);

      final RecipeListChoice choice = await service.chooseList();

      expect(choice.lists, hasLength(1));
      expect(choice.chosen!.id, choice.lists.single.id);
    });

    test('changing the choice later changes where recipes go', () async {
      final ShoppingList a = await listRepository.create('A');
      final ShoppingList b = await listRepository.create('B');

      await service.rememberChoice(a.id);
      expect((await service.chooseList()).chosen!.name, 'A');
      await service.rememberChoice(b.id);
      expect((await service.chooseList()).chosen!.name, 'B');
    });
  });

  group('plan', () {
    test('lists each ingredient as an Item name with its scaled amount as the note', () async {
      final List<RecipeListLine> lines = service.plan(await first(), _recipe, 8);

      expect(lines.map((RecipeListLine l) => l.name), <String>['Chicken thighs', 'Lemons', 'Salt']);
      expect(lines.map((RecipeListLine l) => l.amount), <String?>['1.6 kg', '4', null]);
      expect(lines.any((RecipeListLine l) => l.alreadyOnList), isFalse);
    });

    test('an Item already on the list is marked, whatever its capitals, struck-through ones included', () async {
      final ShoppingList list = await first();
      await addItem(list, 'chicken THIGHS');
      await addItem(list, 'Lemons', struck: true);

      final List<RecipeListLine> lines = service.plan(await first(), _recipe, 4);

      expect(lines.map((RecipeListLine l) => l.alreadyOnList), <bool>[true, true, false]);
    });

    test('an Item that was collected (checked off) is no longer on the list', () async {
      final ShoppingList list = await first();
      await addItem(list, 'Salt', purchased: true);

      expect(service.plan(await first(), _recipe, 4).last.alreadyOnList, isFalse);
    });

    test('a name repeated in the recipe is listed once, and long names are cut', () async {
      final Recipe odd = Recipe(
        id: 'r2',
        title: 'Odd',
        servings: 2,
        ingredients: <RecipeIngredient>[
          const RecipeIngredient(quantity: 1, name: 'salt'),
          const RecipeIngredient(quantity: 2, name: ' Salt '),
          RecipeIngredient(name: 'x' * 200),
          const RecipeIngredient(name: '   '),
        ],
      );

      final List<RecipeListLine> lines = service.plan(await first(), odd, 2);

      expect(lines.length, 2);
      expect(lines[0].name, 'Salt');
      expect(lines[1].name.length, 80);
    });
  });

  group('add', () {
    test('adds each wanted line as a Categorised Item with its quantity and unit, and skips the rest', () async {
      final ShoppingList list = await first();
      await addItem(list, 'Lemons');

      final RecipeListResult result = await service.add(await first(), service.plan(await first(), _recipe, 4));

      expect(result.failed, isFalse);
      expect(result.added, 2);
      expect(categorised, <String>['Chicken thighs', 'Salt']);
      final List<ShoppingItem> items = (await first()).items;
      final ShoppingItem chicken = items.firstWhere((ShoppingItem i) => i.name == 'Chicken thighs');
      expect(chicken.quantity, 800);
      expect(chicken.unit, 'g');
      expect(chicken.note, isNull);
      expect(chicken.categoryId, isNot('x'));
      final ShoppingItem salt = items.firstWhere((ShoppingItem i) => i.name == 'Salt');
      expect(salt.quantity, 1, reason: 'no amount given: one');
      expect(salt.unit, isNull);
      expect(salt.note, isNull);
      expect(items.where((ShoppingItem i) => i.name == 'Lemons'), hasLength(1));
    });

    test('a shared list queues each add for sync', () async {
      final ShoppingList list = await first();
      await listRepository.setHouseholdId(list.id, 'house-1', 'device-1');

      await service.add(await first(), service.plan(await first(), _recipe, 4));

      expect(syncedAdds, <String>['Chicken thighs', 'Lemons', 'Salt']);
    });

    test('an Item that appears between the check and the add is counted, not an error', () async {
      final ShoppingList list = await first();
      final List<RecipeListLine> lines = service.plan(list, _recipe, 4);
      await addItem(list, 'Salt');

      final RecipeListResult result = await service.add(await first(), lines);

      expect(result.failed, isFalse);
      expect(result.added, 2);
      expect(result.alreadyThere, 1);
    });

    test('if one cannot be added, nothing is left on the list and the failure is reported', () async {
      final ShoppingList list = await first();
      int calls = 0;
      final RecipeToListService flaky = RecipeToListService(
        lists: listRepository.getAllOrdered,
        categories: categoryRepository.getAll,
        categorise: (String name, List<Category> categories) async {
          if (++calls == 3) throw StateError('model failed');
          return categories.first.id;
        },
        repositoryFor: (ShoppingList l) => ShoppingListRepository(listId: l.id, listRepository: listRepository),
        voiceHouseholdId: () => null,
        settings: settings,
        onError: (Object e, StackTrace? s, String area) => reported.add(area),
      );

      final RecipeListResult result = await flaky.add(list, flaky.plan(list, _recipe, 4));

      expect(result.failed, isTrue);
      expect((await first()).items, isEmpty, reason: 'the two that were added are taken off again');
      expect(reported, contains('recipes.toList.add'));
    });

    test('everything already on the list adds nothing and is not a failure', () async {
      final ShoppingList list = await first();
      for (final String n in <String>['Chicken thighs', 'Lemons', 'Salt']) {
        await addItem(list, n);
      }

      final RecipeListResult result = await service.add(await first(), service.plan(await first(), _recipe, 4));

      expect(result.failed, isFalse);
      expect(result.added, 0);
    });
  });

  group('planMany (a whole plan)', () {
    const Recipe stew = Recipe(
      id: 's',
      title: 'Stew',
      servings: 2,
      ingredients: <RecipeIngredient>[
        RecipeIngredient(quantity: 1, unit: 'kg', name: 'chicken'),
        RecipeIngredient(quantity: 2, unit: 'cloves', name: 'garlic'),
        RecipeIngredient(quantity: 3, name: 'bananas'),
        RecipeIngredient(name: 'salt'),
      ],
    );
    const Recipe curry = Recipe(
      id: 'c',
      title: 'Curry',
      servings: 4,
      ingredients: <RecipeIngredient>[
        RecipeIngredient(quantity: 1, unit: 'kg', name: 'Chicken'),
        RecipeIngredient(quantity: 1, unit: 'tbsp', name: 'garlic'),
        RecipeIngredient(quantity: 3, name: 'bananas'),
        RecipeIngredient(name: 'Salt'),
      ],
    );

    RecipeListLine line(List<RecipeListLine> lines, String name) =>
        lines.firstWhere((RecipeListLine l) => l.name == name);

    test('each ingredient once, amounts added across the meals and scaled for the servings', () async {
      final List<RecipeListLine> lines = service.planMany(await first(), <PlannedMeal>[
        (recipe: stew, servings: 4), // double: 2 kg chicken, 4 cloves, 6 bananas
        (recipe: curry, servings: 4), // as written: 1 kg chicken, 1 tbsp, 3 bananas
      ]);

      expect(lines.map((RecipeListLine l) => l.name), <String>['Chicken', 'Garlic', 'Bananas', 'Salt']);
      expect(line(lines, 'Chicken').amount, '3 kg');
      expect(line(lines, 'Chicken').quantity, 3);
      expect(line(lines, 'Chicken').unit, 'kg');
      expect(line(lines, 'Bananas').quantity, 9);
      expect(line(lines, 'Bananas').unit, isNull);
    });

    test('amounts that cannot be added are kept side by side in the note, never guessed', () async {
      final List<RecipeListLine> lines = service.planMany(await first(), <PlannedMeal>[
        (recipe: stew, servings: 2),
        (recipe: curry, servings: 4),
      ]);

      final RecipeListLine garlic = line(lines, 'Garlic');
      expect(garlic.amount, '2 cloves + 1 tbsp');
      expect(garlic.note, '2 cloves + 1 tbsp');
      expect(garlic.quantity, 1);
      expect(garlic.unit, isNull);
    });

    test('an ingredient with no amount in any recipe becomes one Item with quantity 1', () async {
      final List<RecipeListLine> lines = service.planMany(await first(), <PlannedMeal>[
        (recipe: stew, servings: 2),
        (recipe: curry, servings: 4),
      ]);

      final RecipeListLine salt = line(lines, 'Salt');
      expect(salt.amount, isNull);
      expect(salt.quantity, 1);
      expect(salt.alreadyOnList, isFalse);
    });

    test('an Item already on the list is marked to be increased, not skipped', () async {
      final ShoppingList list = await first();
      await addItem(list, 'Bananas');

      final List<RecipeListLine> lines = service.planMany(await first(), <PlannedMeal>[(recipe: stew, servings: 2)]);

      expect(line(lines, 'Bananas').updatesExisting, isTrue);
      expect(line(lines, 'Bananas').alreadyOnList, isFalse);
      expect(line(lines, 'Chicken').updatesExisting, isFalse);
    });

    test('an Item already on the list that the recipes give no amount for is left alone', () async {
      final ShoppingList list = await first();
      await addItem(list, 'Salt');

      final List<RecipeListLine> lines = service.planMany(await first(), <PlannedMeal>[(recipe: stew, servings: 2)]);

      expect(line(lines, 'Salt').alreadyOnList, isTrue);
      expect(line(lines, 'Salt').updatesExisting, isFalse);
    });

    test('adding increases an existing Item (no quantity counts as 1), adds the rest, and says which', () async {
      final ShoppingList list = await first();
      await addItem(list, 'Bananas'); // quantity left empty by the helper

      final RecipeListResult result =
          await service.add(await first(), service.planMany(await first(), <PlannedMeal>[(recipe: stew, servings: 2)]));

      expect(result.failed, isFalse);
      expect(result.updated, 1);
      expect(result.added, 3);
      final List<ShoppingItem> items = (await first()).items;
      expect(items.where((ShoppingItem i) => i.name == 'Bananas'), hasLength(1));
      expect(items.firstWhere((ShoppingItem i) => i.name == 'Bananas').quantity, 4, reason: '1 already there + 3');
      expect(items.firstWhere((ShoppingItem i) => i.name == 'Chicken').quantity, 1);
      expect(items.firstWhere((ShoppingItem i) => i.name == 'Chicken').unit, 'kg');
    });

    test('an existing Item with a quantity gets the new amount added to it', () async {
      final ShoppingList list = await first();
      final ShoppingListRepository repo = ShoppingListRepository(listId: list.id, listRepository: listRepository);
      final DateTime now = DateTime.now().toUtc();
      await repo.add(ShoppingItem(
          id: '', name: 'Chicken', categoryId: 'x', quantity: 500, unit: 'g', createdAt: now, updatedAt: now));

      await service.add(await first(), service.planMany(await first(), <PlannedMeal>[(recipe: stew, servings: 2)]));

      final ShoppingItem chicken = (await first()).items.firstWhere((ShoppingItem i) => i.name == 'Chicken');
      expect(chicken.quantity, 1.5);
      expect(chicken.unit, 'kg');
    });

    test('an existing Item of a different kind keeps its quantity and takes the amount in its note', () async {
      final ShoppingList list = await first();
      final ShoppingListRepository repo = ShoppingListRepository(listId: list.id, listRepository: listRepository);
      final DateTime now = DateTime.now().toUtc();
      await repo
          .add(ShoppingItem(id: '', name: 'Chicken', categoryId: 'x', quantity: 2, createdAt: now, updatedAt: now));

      await service.add(await first(), service.planMany(await first(), <PlannedMeal>[(recipe: stew, servings: 2)]));

      final ShoppingItem chicken = (await first()).items.firstWhere((ShoppingItem i) => i.name == 'Chicken');
      expect(chicken.quantity, 2);
      expect(chicken.unit, isNull);
      expect(chicken.note, '+ 1 kg');
    });

    test('a collected Item is not increased: the ingredient is added again as a new Item', () async {
      final ShoppingList list = await first();
      await addItem(list, 'Bananas', purchased: true);

      final List<RecipeListLine> lines = service.planMany(await first(), <PlannedMeal>[(recipe: stew, servings: 2)]);
      expect(line(lines, 'Bananas').updatesExisting, isFalse);
      final RecipeListResult result = await service.add(await first(), lines);

      expect(result.failed, isFalse);
      final List<ShoppingItem> bananas = (await first()).items.where((ShoppingItem i) => i.name == 'Bananas').toList();
      expect(bananas, hasLength(2));
      expect(bananas.where((ShoppingItem i) => i.isPurchased), hasLength(1));
      expect(bananas.firstWhere((ShoppingItem i) => !i.isPurchased).quantity, 3);
    });

    test('shared list: new Items and increases are both queued for sync', () async {
      final ShoppingList list = await first();
      await addItem(list, 'Bananas');
      await listRepository.setHouseholdId(list.id, 'house-1', 'device-1');
      final List<String> updates = <String>[];
      final RecipeToListService shared = RecipeToListService(
        lists: listRepository.getAllOrdered,
        categories: categoryRepository.getAll,
        categorise: (String name, List<Category> categories) async => categories.first.id,
        repositoryFor: (ShoppingList l) {
          final ShoppingListRepository repo = ShoppingListRepository(listId: l.id, listRepository: listRepository);
          repo.onLocalAdd = (ShoppingItem i) {
            syncedAdds.add(i.name);
          };
          repo.onLocalUpdate = (ShoppingItem i) {
            updates.add(i.name);
          };
          return repo;
        },
        voiceHouseholdId: () => null,
        settings: settings,
      );

      await shared.add(await first(), shared.planMany(await first(), <PlannedMeal>[(recipe: stew, servings: 2)]));

      expect(updates, <String>['Bananas']);
      expect(syncedAdds, containsAll(<String>['Chicken', 'Garlic', 'Salt']));
    });

    test('if one step fails, new Items are removed and increased ones put back as they were', () async {
      final ShoppingList list = await first();
      await addItem(list, 'Bananas');
      int calls = 0;
      final RecipeToListService flaky = RecipeToListService(
        lists: listRepository.getAllOrdered,
        categories: categoryRepository.getAll,
        categorise: (String name, List<Category> categories) async {
          if (++calls == 2) throw StateError('model failed');
          return categories.first.id;
        },
        repositoryFor: (ShoppingList l) => ShoppingListRepository(listId: l.id, listRepository: listRepository),
        voiceHouseholdId: () => null,
        settings: settings,
        onError: (Object e, StackTrace? s, String area) => reported.add(area),
      );

      final RecipeListResult result =
          await flaky.add(await first(), flaky.planMany(await first(), <PlannedMeal>[(recipe: stew, servings: 2)]));

      expect(result.failed, isTrue);
      final List<ShoppingItem> items = (await first()).items;
      expect(items.map((ShoppingItem i) => i.name), <String>['Bananas'], reason: 'the new ones are gone');
      expect(items.single.quantity, isNull, reason: 'the increase was undone');
      expect(reported, contains('recipes.toList.add'));
    });
  });
}
