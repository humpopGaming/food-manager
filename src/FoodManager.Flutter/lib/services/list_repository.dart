import 'package:uuid/uuid.dart';

import '../models/category.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import 'json_store.dart';

/// Orders [categories] according to one list's own `categoryOrder` (FR-012);
/// any category not yet present there sorts to the end, in [categories]'s
/// own order (Edge Case: a newly created global Category defaults to the
/// end of every list's display order until the user reorders it there).
List<Category> orderCategoriesForList(List<Category> categories, List<String> categoryOrder) {
  final List<Category> ordered = <Category>[];
  for (final String id in categoryOrder) {
    for (final Category c in categories) {
      if (c.id == id) {
        ordered.add(c);
        break;
      }
    }
  }
  for (final Category c in categories) {
    if (!ordered.contains(c)) {
      ordered.add(c);
    }
  }
  return ordered;
}

/// What Items a [ListRepository.duplicate] copies onto the new list
/// (Acceptance Scenario 1).
enum DuplicateListMode { whole, unpurchased, purchased, empty }

/// CRUD/reorder/duplicate for [ShoppingList] entities, backed by `lists.json`
/// in the app's documents directory (seeded from the bundled asset on first
/// run). Each list embeds its own Items and its own Category display order
/// (research.md §1/§2).
class ListRepository {
  ListRepository()
      : _store = JsonStore(fileName: 'lists.json', seedAssetPath: 'assets/data/lists.json'),
        _categoriesStore = JsonStore(fileName: 'categories.json', seedAssetPath: 'assets/data/categories.json');

  static const Uuid _uuid = Uuid();

  final JsonStore _store;
  // Read-only use here: seeding a new list's initial categoryOrder from the
  // current global category set (see `create`). Never written by this class.
  final JsonStore _categoriesStore;

  /// Hooks called after a successful local rename/delete of a *shared* list,
  /// wired by `AppServices` to `HouseholdSyncService`'s enqueue methods. Never
  /// called for a local-only list (no `householdId`) — preserves FR-006 by
  /// construction.
  void Function(String householdId, String name)? onLocalRename;
  void Function(String householdId)? onLocalDelete;

  Future<List<ShoppingList>> getAllOrdered() async {
    final Map<String, dynamic> doc = await _store.read();
    final List<ShoppingList> lists = _listsOf(doc);
    lists.sort((ShoppingList a, ShoppingList b) => a.displayOrder.compareTo(b.displayOrder));
    return lists;
  }

  /// The user's list when they have exactly one, else null. Connecting Alexa with no originating
  /// list (from Settings) uses it as the voice list: with a single list there is nothing to ask.
  Future<ShoppingList?> onlyList() async {
    final List<ShoppingList> lists = await getAllOrdered();
    return lists.length == 1 ? lists.single : null;
  }

  Future<ShoppingList> getById(String id) async {
    final List<ShoppingList> lists = await getAllOrdered();
    return lists.firstWhere(
      (ShoppingList l) => l.id == id,
      orElse: () => throw StateError('List $id not found.'),
    );
  }

  /// Creates a new list named [name] (rejects empty/whitespace-only, FR-005),
  /// appended after every existing list's `displayOrder`. Its `categoryOrder`
  /// is seeded from the current global category set's own order, so it
  /// displays sensibly immediately rather than relying solely on the
  /// not-yet-present-sorts-to-end fallback (Edge Case) for every category.
  Future<ShoppingList> create(String name) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      final String validName = validateListName(name);
      final int maxOrder = lists.isEmpty
          ? -1
          : lists.map((ShoppingList l) => l.displayOrder).reduce((int a, int b) => a > b ? a : b);
      final List<String> categoryOrder = await _currentCategoryIdsInOrder();
      final DateTime now = DateTime.now().toUtc();
      final ShoppingList created = ShoppingList(
        id: _uuid.v4(),
        name: validName,
        displayOrder: maxOrder + 1,
        categoryOrder: categoryOrder,
        items: <ShoppingItem>[],
        createdAt: now,
        updatedAt: now,
      );
      lists.add(created);
      _writeBack(doc, lists);
      return created;
    });
  }

  /// Persists a new Lists-Home display order for every list named in
  /// [orderedIds] (used after a press-hold-then-drag reorder, FR-015).
  Future<void> saveOrder(List<String> orderedIds) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      for (int i = 0; i < orderedIds.length; i++) {
        lists.firstWhere((ShoppingList l) => l.id == orderedIds[i]).displayOrder = i;
      }
      _writeBack(doc, lists);
    });
  }

  /// A newly created global Category is appended to the end of every
  /// existing list's `categoryOrder` (Edge Case) — a no-op for any list that
  /// already has [categoryId] present.
  Future<void> appendCategoryToAllLists(String categoryId) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      for (final ShoppingList list in lists) {
        if (!list.categoryOrder.contains(categoryId)) {
          list.categoryOrder.add(categoryId);
        }
      }
      _writeBack(doc, lists);
    });
  }

  /// Renames [listId] (rejects empty/whitespace-only after `trim()`, FR-005),
  /// bumping its `updatedAt`.
  Future<void> rename(String listId, String name) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      final ShoppingList target = lists.firstWhere((ShoppingList l) => l.id == listId);
      final String validName = validateListName(name);
      target.name = validName;
      target.updatedAt = DateTime.now().toUtc();
      _writeBack(doc, lists);
      final String? householdId = target.householdId;
      if (householdId != null) {
        onLocalRename?.call(householdId, validName);
      }
    });
  }

  /// Persists the Edit List Sheet's badge colours (background, letters,
  /// outline; null text/outline means auto/none)
  /// (STITCH-HANDOVER.md §15) — purely local/decorative, unlike [rename] it
  /// has no validation and never broadcasts to other household members.
  Future<void> updateAppearance(String listId, {required String color, String? textColor, String? outlineColor}) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      final ShoppingList target = lists.firstWhere((ShoppingList l) => l.id == listId);
      target.color = color;
      target.textColor = textColor;
      target.outlineColor = outlineColor;
      target.updatedAt = DateTime.now().toUtc();
      _writeBack(doc, lists);
    });
  }

  /// Applies an already-confirmed remote rename directly to the local list —
  /// used by the `ListRenamed` SignalR handler (contracts §5), bypassing
  /// [rename]'s validation since this is a sync of another member's
  /// already-applied change, not a new local mutation.
  Future<void> applyRemoteRename(String householdId, String name) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      final ShoppingList? target = _findByHouseholdId(lists, householdId);
      if (target == null) {
        return;
      }
      target.name = name;
      target.updatedAt = DateTime.now().toUtc();
      _writeBack(doc, lists);
    });
  }

  /// Permanently removes [listId] and its items.
  Future<void> delete(String listId) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      String? householdId;
      for (final ShoppingList l in lists) {
        if (l.id == listId) {
          householdId = l.householdId;
          break;
        }
      }
      lists.removeWhere((ShoppingList l) => l.id == listId);
      _writeBack(doc, lists);
      if (householdId != null) {
        onLocalDelete?.call(householdId);
      }
    });
  }

  /// Creates a fresh, independent copy of [listId] named `"<name> copy"`
  /// (FR-019, Acceptance Scenarios 1-3): the same `categoryOrder`, and
  /// `items` filtered by [mode], with fresh ids on both the list and every
  /// copied item so editing one list never affects the other. The duplicate
  /// is always local-only — `householdId`/`ownerDeviceId` are never copied,
  /// regardless of whether the source is shared (Acceptance Scenario 4).
  Future<ShoppingList> duplicate(String listId, DuplicateListMode mode) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      final ShoppingList source = lists.firstWhere((ShoppingList l) => l.id == listId);
      final int maxOrder = lists.map((ShoppingList l) => l.displayOrder).reduce((int a, int b) => a > b ? a : b);
      final List<ShoppingItem> sourceItems = switch (mode) {
        DuplicateListMode.whole => source.items,
        DuplicateListMode.unpurchased => source.items.where((ShoppingItem i) => !i.isPurchased).toList(),
        DuplicateListMode.purchased => source.items.where((ShoppingItem i) => i.isPurchased).toList(),
        DuplicateListMode.empty => <ShoppingItem>[],
      };
      final DateTime now = DateTime.now().toUtc();
      final List<ShoppingItem> copiedItems = sourceItems
          .map((ShoppingItem i) => ShoppingItem(
                id: _uuid.v4(),
                name: i.name,
                categoryId: i.categoryId,
                quantity: i.quantity,
                unit: i.unit,
                note: i.note,
                source: i.source,
                isPurchased: i.isPurchased,
                isStruck: i.isStruck,
                checkedAt: i.checkedAt,
                createdAt: i.createdAt,
                updatedAt: i.updatedAt,
              ))
          .toList();
      final ShoppingList created = ShoppingList(
        id: _uuid.v4(),
        name: '${source.name} copy',
        displayOrder: maxOrder + 1,
        categoryOrder: List<String>.of(source.categoryOrder),
        items: copiedItems,
        createdAt: now,
        updatedAt: now,
      );
      lists.add(created);
      _writeBack(doc, lists);
      return created;
    });
  }

  /// Re-inserts [list] as-is (same id/items/categoryOrder) — used only to
  /// undo a just-completed [delete] within its brief undo window (FR-018),
  /// consistent with existing Item-deletion undo behavior.
  Future<void> restore(ShoppingList list) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc)..add(list);
      _writeBack(doc, lists);
    });
  }

  /// Applies an already-confirmed remote delete directly to the local list —
  /// used by the `ListDeleted` SignalR handler (contracts §5). A no-op if no
  /// local list is shared under [householdId] (idempotent).
  Future<void> applyRemoteDelete(String householdId) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc)..removeWhere((ShoppingList l) => l.householdId == householdId);
      _writeBack(doc, lists);
    });
  }

  ShoppingList? _findByHouseholdId(List<ShoppingList> lists, String householdId) {
    for (final ShoppingList l in lists) {
      if (l.householdId == householdId) {
        return l;
      }
    }
    return null;
  }

  /// Persists a full replacement of [listId]'s own Category display order
  /// (FR-012) — the write-path counterpart to [orderCategoriesForList]'s
  /// read/display path, and what makes a per-list order persist across
  /// restarts (SC-006).
  Future<void> setCategoryOrder(String listId, List<String> orderedIds) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      final ShoppingList target = lists.firstWhere((ShoppingList l) => l.id == listId);
      target.categoryOrder = orderedIds;
      target.updatedAt = DateTime.now().toUtc();
      _writeBack(doc, lists);
    });
  }

  /// Records that [listId] is now shared under [householdId], owned by
  /// [ownerDeviceId] (research.md §4). Pass both null to clear sharing state.
  Future<void> setHouseholdId(String listId, String? householdId, String? ownerDeviceId) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      final ShoppingList target = lists.firstWhere((ShoppingList l) => l.id == listId);
      target.householdId = householdId;
      target.ownerDeviceId = ownerDeviceId;
      target.updatedAt = DateTime.now().toUtc();
      _writeBack(doc, lists);
    });
  }

  /// Atomically reads-mutates-writes [listId]'s nested `items` (used by
  /// [ShoppingListRepository], which shares this instance rather than opening
  /// a second `JsonStore` against the same `lists.json` file — two separate
  /// `JsonStore` instances on one file would not serialize writes against
  /// each other).
  Future<T> updateItems<T>(String listId, Future<T> Function(List<ShoppingItem> items) mutate) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      final ShoppingList target = lists.firstWhere(
        (ShoppingList l) => l.id == listId,
        orElse: () => throw StateError('List $listId not found.'),
      );
      final T result = await mutate(target.items);
      _writeBack(doc, lists);
      return result;
    });
  }

  /// [updateItems] for a caller to whom a list that has gone is no error: [mutate] is then not run
  /// and the result is null.
  Future<T?> updateItemsIfPresent<T>(String listId, T Function(List<ShoppingItem> items) mutate) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingList> lists = _listsOf(doc);
      for (final ShoppingList list in lists) {
        if (list.id == listId) {
          final T result = mutate(list.items);
          _writeBack(doc, lists);
          return result;
        }
      }
      return null;
    });
  }

  Future<List<String>> _currentCategoryIdsInOrder() async {
    final Map<String, dynamic> doc = await _categoriesStore.read();
    final List<dynamic> raw = doc['categories'] as List<dynamic>? ?? <dynamic>[];
    return raw.map((dynamic e) => (e as Map<String, dynamic>)['id'] as String).toList();
  }

  List<ShoppingList> _listsOf(Map<String, dynamic> doc) {
    final List<dynamic> raw = doc['lists'] as List<dynamic>? ?? <dynamic>[];
    return raw.map((dynamic e) => ShoppingList.fromJson(e as Map<String, dynamic>)).toList();
  }

  void _writeBack(Map<String, dynamic> doc, List<ShoppingList> lists) {
    doc['lists'] = lists.map((ShoppingList l) => l.toJson()).toList();
  }
}
