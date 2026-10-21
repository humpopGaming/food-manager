import '../models/category.dart';
import '../models/recipe.dart';
import '../models/shopping_amounts.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import 'duplicate_item_exception.dart';
import 'error_reporting_service.dart';
import 'settings_service.dart';
import 'shopping_list_repository.dart';

/// Which Shopping List a recipe goes to, and the other lists to pick from.
class RecipeListChoice {
  const RecipeListChoice({required this.lists, required this.chosen});

  final List<ShoppingList> lists;

  /// Null when the user has to pick: there is more than one list and no default has been chosen.
  final ShoppingList? chosen;
}

/// One ingredient as it would go onto the list.
class RecipeListLine {
  const RecipeListLine({
    required this.name,
    required this.amount,
    required this.alreadyOnList,
    this.updatesExisting = false,
    this.quantity = 1,
    this.unit,
    this.note,
  });

  /// The Item name, as it will appear on the list.
  final String name;

  /// What is needed, to show ("500 g", "3 kg", "2 cloves + 1 tbsp"); null when no amount was given.
  final String? amount;

  /// An Item with this name is already on the chosen list and this line leaves it alone.
  final bool alreadyOnList;

  /// An Item with this name is already on the list and this line adds to its amount.
  final bool updatesExisting;

  /// What goes on the Item: its quantity and unit (a recipe amount; 1 when none was given), and a note when
  /// the amounts could not be added into one.
  final double quantity;
  final String? unit;
  final String? note;
}

/// What adding did.
class RecipeListResult {
  const RecipeListResult.added({required this.added, required this.alreadyThere, this.updated = 0}) : failed = false;
  const RecipeListResult.failed()
      : added = 0,
        alreadyThere = 0,
        updated = 0,
        failed = true;

  /// New Items put on the list.
  final int added;

  /// Items that were already on the list and had their amount increased.
  final int updated;

  /// Lines that turned out to be on the list already (it can change between the check and the add).
  final int alreadyThere;

  /// Something went wrong; nothing was added or changed.
  final bool failed;
}

/// A planned meal's recipe, for working out a whole plan's shopping.
typedef PlannedMeal = ({Recipe recipe, int servings});

/// Turns a recipe's (or a plan's) ingredients into Shopping List Items (#76 P4e, #75 P6c). It is the one place
/// that knows which list to use, which ingredients are already there, how amounts add up, and how an
/// ingredient becomes an Item. Items go through the same path as one typed on the list: Categorised on the
/// device, saved, and, for a shared list, queued for sync. Local-first: nothing here needs a connection.
class RecipeToListService {
  RecipeToListService({
    required Future<List<ShoppingList>> Function() lists,
    required Future<List<Category>> Function() categories,
    required Future<String> Function(String name, List<Category> categories) categorise,
    required ShoppingListRepository Function(ShoppingList list) repositoryFor,
    required String? Function() voiceHouseholdId,
    required SettingsService settings,
    ErrorReporter? onError,
  })  : _lists = lists,
        _categories = categories,
        _categorise = categorise,
        _repositoryFor = repositoryFor,
        _voiceHouseholdId = voiceHouseholdId,
        _settings = settings,
        _onError = onError;

  final Future<List<ShoppingList>> Function() _lists;
  final Future<List<Category>> Function() _categories;
  final Future<String> Function(String name, List<Category> categories) _categorise;
  final ShoppingListRepository Function(ShoppingList list) _repositoryFor;
  final String? Function() _voiceHouseholdId;
  final SettingsService _settings;
  final ErrorReporter? _onError;

  /// The list to use: the one the user chose last time; otherwise the list connected to Alexa; otherwise
  /// the only list. With several lists and nothing chosen, [RecipeListChoice.chosen] is null and the
  /// UI asks (and then calls [rememberChoice]).
  Future<RecipeListChoice> chooseList() async {
    final List<ShoppingList> lists = await _lists();
    String? savedId;
    try {
      savedId = await _settings.getRecipeDefaultListId();
    } catch (e, st) {
      _onError?.call(e, st, 'recipes.toList.defaultList');
    }
    ShoppingList? chosen;
    if (savedId != null) chosen = _byId(lists, savedId); // a deleted list falls through to the rules below
    if (chosen == null) {
      final String? voiceId = _voiceHouseholdId();
      if (voiceId != null) {
        for (final ShoppingList l in lists) {
          if (l.householdId == voiceId) chosen = l;
        }
      }
    }
    if (chosen == null && lists.length == 1) chosen = lists.single;
    return RecipeListChoice(lists: lists, chosen: chosen);
  }

  /// Makes [listId] the list recipes go to from now on. Never throws.
  Future<void> rememberChoice(String listId) async {
    try {
      await _settings.setRecipeDefaultListId(listId);
    } catch (e, st) {
      _onError?.call(e, st, 'recipes.toList.rememberList');
    }
  }

  /// The ingredients of [recipe] scaled for [servings], each marked if [list] already has it (those are
  /// skipped). A name repeated within the recipe is listed once. Items that are collected (checked off) count
  /// as gone, as a struck-through one still counts as on the list.
  List<RecipeListLine> plan(ShoppingList list, Recipe recipe, int servings) {
    final Set<String> onList = <String>{
      for (final ShoppingItem i in list.items)
        if (!i.isPurchased) _key(i.name),
    };
    final Set<String> seen = <String>{};
    final List<RecipeListLine> lines = <RecipeListLine>[];
    for (final RecipeIngredient ingredient in recipe.ingredients) {
      final String name = _itemName(ingredient.name);
      if (name.isEmpty || !seen.add(_key(name))) continue;
      final double? quantity = ingredient.quantity == null ? null : ingredient.quantity! * servings / recipe.servings;
      final AmountAccumulator amount = AmountAccumulator()..add(quantity, ingredient.unit);
      lines.add(_line(name, amount, alreadyOnList: onList.contains(_key(name))));
    }
    return lines;
  }

  /// The shopping for several planned meals: each ingredient once, its amounts added up (three recipes that
  /// need 1 kg of chicken make "3 kg"), and an Item already on [list] marked to have its amount increased.
  /// Amounts that cannot be added into one (cloves and tablespoons) are kept side by side in the note.
  List<RecipeListLine> planMany(ShoppingList list, List<PlannedMeal> meals) {
    final Map<String, String> names = <String, String>{};
    final Map<String, AmountAccumulator> amounts = <String, AmountAccumulator>{};
    for (final PlannedMeal meal in meals) {
      for (final RecipeIngredient ingredient in meal.recipe.ingredients) {
        final String name = _itemName(ingredient.name);
        if (name.isEmpty) continue;
        final String key = _key(name);
        names.putIfAbsent(key, () => name);
        final double? quantity =
            ingredient.quantity == null ? null : ingredient.quantity! * meal.servings / meal.recipe.servings;
        amounts.putIfAbsent(key, AmountAccumulator.new).add(quantity, ingredient.unit);
      }
    }
    final Set<String> onList = <String>{
      for (final ShoppingItem i in list.items)
        if (!i.isPurchased) _key(i.name),
    };
    return <RecipeListLine>[
      for (final MapEntry<String, String> e in names.entries)
        _line(e.value, amounts[e.key]!, alreadyOnList: false, existing: onList.contains(e.key)),
    ];
  }

  /// One line from the amounts an ingredient is needed in. [existing] means an Item is already on the list:
  /// the line then increases its amount, or, when the recipe gave none ("salt"), leaves it alone.
  RecipeListLine _line(String name, AmountAccumulator amount, {required bool alreadyOnList, bool existing = false}) {
    final List<ListAmount> parts = amount.parts;
    final String? label = parts.isEmpty ? null : describeAmounts(parts);
    if (existing && parts.isEmpty) {
      return RecipeListLine(name: name, amount: null, alreadyOnList: true);
    }
    if (parts.length > 1) {
      // Not the same kind of thing: one Item, with every amount in its note.
      return RecipeListLine(
        name: name,
        amount: label,
        alreadyOnList: alreadyOnList,
        updatesExisting: existing,
        quantity: 1,
        note: label,
      );
    }
    return RecipeListLine(
      name: name,
      amount: label,
      alreadyOnList: alreadyOnList,
      updatesExisting: existing,
      quantity: parts.isEmpty ? 1 : parts.single.quantity,
      unit: parts.isEmpty ? null : parts.single.unit,
    );
  }

  /// Adds [lines] to [list] (skipping any already on it, and increasing the amount of any marked as
  /// updating). All or nothing: if one cannot be saved, whatever was added or changed in this go is undone, so
  /// the user never ends up with half a plan on the list.
  Future<RecipeListResult> add(ShoppingList list, List<RecipeListLine> lines) async {
    final List<RecipeListLine> wanted = lines.where((RecipeListLine l) => !l.alreadyOnList).toList();
    if (wanted.isEmpty) return const RecipeListResult.added(added: 0, alreadyThere: 0);
    final ShoppingListRepository repository = _repositoryFor(list);
    final List<ShoppingItem> created = <ShoppingItem>[];
    final List<ShoppingItem> before = <ShoppingItem>[];
    int updated = 0;
    int alreadyThere = 0;
    try {
      final List<ShoppingItem> current = await repository.getAll();
      List<Category>? categories;
      for (final RecipeListLine line in wanted) {
        final ShoppingItem? existing = line.updatesExisting ? _uncollected(current, line.name) : null;
        if (existing != null) {
          before.add(existing.copyWith());
          await repository.update(_increased(existing, line));
          updated++;
          continue;
        }
        categories ??= await _categories();
        final String categoryId = await _categorise(line.name, categories);
        final DateTime now = DateTime.now().toUtc();
        try {
          created.add(await repository.add(
            ShoppingItem(
              id: '',
              name: line.name,
              categoryId: categoryId,
              quantity: line.quantity,
              unit: line.unit,
              note: line.note,
              createdAt: now,
              updatedAt: now,
            ),
            ignoreCollected: true,
          ));
        } on DuplicateItemException {
          alreadyThere++;
        }
      }
      return RecipeListResult.added(added: created.length, alreadyThere: alreadyThere, updated: updated);
    } catch (error, stack) {
      _onError?.call(error, stack, 'recipes.toList.add');
      for (final ShoppingItem item in created) {
        try {
          await repository.delete(item.id);
        } catch (e, st) {
          _onError?.call(e, st, 'recipes.toList.rollback');
        }
      }
      for (final ShoppingItem original in before) {
        try {
          await repository.update(original);
        } catch (e, st) {
          _onError?.call(e, st, 'recipes.toList.rollback');
        }
      }
      return const RecipeListResult.failed();
    }
  }

  /// [existing] with [line]'s amount added: its quantity goes up when they are the same kind of thing
  /// (an Item with no quantity counts as 1); otherwise the amount is added to its note.
  static ShoppingItem _increased(ShoppingItem existing, RecipeListLine line) {
    final ShoppingItem next = existing.copyWith();
    if (line.note == null) {
      final ListAmount? merged = mergeAmount(existing.quantity, existing.unit, ListAmount(line.quantity, line.unit));
      if (merged != null) {
        next.quantity = merged.quantity;
        next.unit = merged.unit;
        return next;
      }
    }
    final String extra = line.note ?? ListAmount(line.quantity, line.unit).label;
    next.note = (existing.note == null || existing.note!.trim().isEmpty) ? '+ $extra' : '${existing.note} + $extra';
    next.quantity ??= 1;
    return next;
  }

  static ShoppingItem? _uncollected(List<ShoppingItem> items, String name) {
    for (final ShoppingItem i in items) {
      if (!i.isPurchased && _key(i.name) == _key(name)) return i;
    }
    return null;
  }

  static ShoppingList? _byId(List<ShoppingList> lists, String id) {
    for (final ShoppingList l in lists) {
      if (l.id == id) return l;
    }
    return null;
  }

  static String _key(String name) => name.trim().toLowerCase();

  /// "chicken thighs" -> "Chicken thighs", cut to the length an Item name may have.
  static String _itemName(String raw) {
    final String name = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) return '';
    final String clipped = name.length > kMaxItemNameLength ? name.substring(0, kMaxItemNameLength).trimRight() : name;
    return clipped[0].toUpperCase() + clipped.substring(1);
  }
}
