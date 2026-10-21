import '../models/category.dart';
import '../models/recipe.dart';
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
  const RecipeListLine({required this.name, required this.amount, required this.alreadyOnList});

  /// The Item name, as it will appear on the list.
  final String name;

  /// What the recipe needs ("500 g", "1½ cups"), kept as the Item's note; null when it gave none.
  final String? amount;

  /// An Item with this name is already on the chosen list, so it is skipped.
  final bool alreadyOnList;
}

/// What adding did.
class RecipeListResult {
  const RecipeListResult.added({required this.added, required this.alreadyThere}) : failed = false;
  const RecipeListResult.failed()
      : added = 0,
        alreadyThere = 0,
        failed = true;

  final int added;

  /// Lines that turned out to be on the list already (it can change between the check and the add).
  final int alreadyThere;

  /// Something went wrong; nothing was added.
  final bool failed;
}

/// Turns a recipe's ingredients into Shopping List Items (#76, P4e). It is the one place that knows
/// which list to use, which ingredients are already there, and how an ingredient becomes an Item.
/// Items go through the same path as one typed on the list: Categorised on the device, saved, and,
/// for a shared list, queued for sync. Local-first: nothing here needs a connection.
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

  /// The ingredients of [recipe] scaled for [servings], each marked if [list] already has it. A name
  /// repeated within the recipe is listed once. Items that are collected (checked off) count as gone,
  /// as a struck-through one still counts as on the list.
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
      final String amount = ingredient.amountText(fromServings: recipe.servings, toServings: servings);
      lines.add(RecipeListLine(
          name: name, amount: amount.isEmpty ? null : amount, alreadyOnList: onList.contains(_key(name))));
    }
    return lines;
  }

  /// Adds [lines] (skipping any already on the list) to [list]. All or nothing: if one cannot be
  /// saved, the ones already added in this go are removed again, so the user never ends up with half a
  /// recipe on the list.
  Future<RecipeListResult> add(ShoppingList list, List<RecipeListLine> lines) async {
    final List<RecipeListLine> wanted = lines.where((RecipeListLine l) => !l.alreadyOnList).toList();
    if (wanted.isEmpty) return const RecipeListResult.added(added: 0, alreadyThere: 0);
    final ShoppingListRepository repository = _repositoryFor(list);
    final List<ShoppingItem> added = <ShoppingItem>[];
    int alreadyThere = 0;
    try {
      final List<Category> categories = await _categories();
      for (final RecipeListLine line in wanted) {
        final String categoryId = await _categorise(line.name, categories);
        final DateTime now = DateTime.now().toUtc();
        try {
          added.add(await repository.add(ShoppingItem(
            id: '',
            name: line.name,
            categoryId: categoryId,
            quantity: 1,
            note: line.amount,
            createdAt: now,
            updatedAt: now,
          )));
        } on DuplicateItemException {
          alreadyThere++;
        }
      }
      return RecipeListResult.added(added: added.length, alreadyThere: alreadyThere);
    } catch (error, stack) {
      _onError?.call(error, stack, 'recipes.toList.add');
      for (final ShoppingItem item in added) {
        try {
          await repository.delete(item.id);
        } catch (e, st) {
          _onError?.call(e, st, 'recipes.toList.rollback');
        }
      }
      return const RecipeListResult.failed();
    }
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
