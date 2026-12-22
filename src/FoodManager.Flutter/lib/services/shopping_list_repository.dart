import 'package:uuid/uuid.dart';

import '../models/categorisation_suggestion.dart';
import '../models/category.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import 'duplicate_item_exception.dart';
import 'list_repository.dart';

/// CRUD for one [ShoppingList]'s items, scoped to [listId] and delegating all
/// persistence to the shared [ListRepository] instance's slice of
/// `lists.json` (spec 006 — no longer its own flat `shopping-list.json`).
class ShoppingListRepository {
  ShoppingListRepository({required String listId, required ListRepository listRepository})
      : _listId = listId,
        _listRepository = listRepository;

  static const Uuid _uuid = Uuid();

  final String _listId;
  final ListRepository _listRepository;

  String get listId => _listId;

  /// Hooks called after each successful local mutation, wired by
  /// `AppServices` to `HouseholdSyncService`'s enqueue methods. Left unset
  /// (no-op) for a list that has never been shared — preserves FR-006 by
  /// construction, since nothing here ever touches the network directly.
  void Function(ShoppingItem item)? onLocalAdd;
  void Function(ShoppingItem item)? onLocalUpdate;
  void Function(String id)? onLocalDelete;

  Future<List<ShoppingItem>> getAll() async {
    final ShoppingList list = await _listRepository.getById(_listId);
    return list.items;
  }

  /// Adds [item], assigning it a fresh id and timestamps. Throws
  /// [DuplicateItemException] if an item with the same name (case
  /// insensitive) is already on this list. With [ignoreCollected], an Item
  /// that has been collected (checked off) does not count: buying it again
  /// is a new Item (the Meal Planner's shopping does this).
  ///
  /// The name is trimmed and its first letter upper-cased here, not in the
  /// UI, so every way of adding an item reads the same (the server applies
  /// the same rule to voice-added items).
  Future<ShoppingItem> add(ShoppingItem item, {bool ignoreCollected = false}) {
    final String name = _capitalised(item.name);
    return _listRepository.updateItems<ShoppingItem>(_listId, (List<ShoppingItem> items) async {
      final bool exists = items.any(
        (ShoppingItem i) => i.name.toLowerCase() == name.toLowerCase() && !(ignoreCollected && i.isPurchased),
      );
      if (exists) {
        throw DuplicateItemException(name);
      }
      final DateTime now = DateTime.now().toUtc();
      final ShoppingItem added = ShoppingItem(
        id: _uuid.v4(),
        name: name,
        categoryId: item.categoryId,
        quantity: item.quantity,
        unit: item.unit,
        note: item.note,
        source: item.source,
        isPurchased: item.isPurchased,
        isStruck: item.isStruck,
        checkedAt: item.checkedAt,
        createdAt: now,
        updatedAt: now,
        // Restoring a deleted Item (undo) keeps what was suggested for it.
        suggestion: item.suggestion,
      );
      items.add(added);
      onLocalAdd?.call(added);
      return added;
    });
  }

  static String _capitalised(String raw) {
    final String trimmed = raw.trim();
    return trimmed.isEmpty ? trimmed : trimmed[0].toUpperCase() + trimmed.substring(1);
  }

  Future<void> update(ShoppingItem item) {
    return _listRepository.updateItems<void>(_listId, (List<ShoppingItem> items) async {
      final int index = items.indexWhere((ShoppingItem i) => i.id == item.id);
      if (index < 0) {
        throw StateError('Item ${item.id} not found.');
      }
      item.updatedAt = DateTime.now().toUtc();
      _keepSuggestion(from: items[index], on: item);
      items[index] = item;
      onLocalUpdate?.call(item);
    });
  }

  /// Applies an already-confirmed remote item (add or update) directly to
  /// the local store — bypasses [add]'s duplicate-name check since this is
  /// not a new local mutation, just a sync of another household member's
  /// already-applied change (User Story 3).
  Future<void> applyRemote(ShoppingItem item) {
    return _listRepository.updateItems<void>(_listId, (List<ShoppingItem> items) async {
      final int index = items.indexWhere((ShoppingItem i) => i.id == item.id);
      if (index >= 0) {
        _keepSuggestion(from: items[index], on: item);
        items[index] = item;
      } else {
        items.add(item);
      }
    });
  }

  /// Puts the Item [id] in [categoryId] if it is still Uncategorised, returning it, or null if it
  /// has gone or has a Category by now. Does not call [onLocalUpdate]: the caller queues the sync.
  Future<ShoppingItem?> fileUncategorised(String id, String categoryId) {
    return _listRepository.updateItems<ShoppingItem?>(_listId, (List<ShoppingItem> items) async {
      for (final ShoppingItem item in items) {
        if (item.id == id && item.categoryId == kUncategorizedId) {
          item.categoryId = categoryId;
          item.updatedAt = DateTime.now().toUtc();
          return item;
        }
      }
      return null;
    });
  }

  /// Applies an already-confirmed remote delete directly to the local store.
  Future<void> applyRemoteDelete(String id) {
    return _listRepository.updateItems<void>(_listId, (List<ShoppingItem> items) async {
      items.removeWhere((ShoppingItem i) => i.id == id);
    });
  }

  Future<void> delete(String id) {
    return _listRepository.updateItems<void>(_listId, (List<ShoppingItem> items) async {
      items.removeWhere((ShoppingItem i) => i.id == id);
      onLocalDelete?.call(id);
    });
  }

  Future<void> deletePurchased() {
    return _listRepository.updateItems<void>(_listId, (List<ShoppingItem> items) async {
      items.removeWhere((ShoppingItem i) => i.isPurchased);
    });
  }

  /// Persists the full list in the given order (used after a drag reorder or
  /// recategorization).
  Future<void> saveAll(List<ShoppingItem> newItems) {
    return _listRepository.updateItems<void>(_listId, (List<ShoppingItem> items) async {
      final Map<String, ShoppingItem> stored = <String, ShoppingItem>{for (final ShoppingItem i in items) i.id: i};
      for (final ShoppingItem item in newItems) {
        final ShoppingItem? previous = stored[item.id];
        if (previous != null) {
          _keepSuggestion(from: previous, on: item);
        }
      }
      items
        ..clear()
        ..addAll(newItems);
    });
  }

  /// The stored suggestion belongs to `CategorisationTelemetryService`: a caller holding an older
  /// (or a server's) copy of the Item must not lose or rewind it.
  static void _keepSuggestion({required ShoppingItem from, required ShoppingItem on}) =>
      on.suggestion = from.suggestion;

  /// With [settleSuggestions], the only writes of an Item's suggestion (spec 033). [transition]
  /// returns the new value, or null to leave it; the result is null then, or when the Item or its
  /// list has gone. Nothing is queued for sync.
  Future<CategorisationSuggestion?> updateSuggestion(
    String itemId,
    CategorisationSuggestion? Function(CategorisationSuggestion? stored) transition,
  ) {
    return _listRepository.updateItemsIfPresent<CategorisationSuggestion?>(_listId, (List<ShoppingItem> items) {
      for (final ShoppingItem item in items) {
        if (item.id == itemId) {
          final CategorisationSuggestion? next = transition(item.suggestion);
          if (next != null) {
            item.suggestion = next;
          }
          return next;
        }
      }
      return null;
    });
  }

  /// Applies [transition] to the suggestion of each Item in [itemIds] in one write, returning what
  /// each held before. Items without one, or already gone, are left out.
  Future<Map<String, CategorisationSuggestion>> settleSuggestions(
    Set<String> itemIds,
    CategorisationSuggestion Function(CategorisationSuggestion stored) transition,
  ) async {
    final Map<String, CategorisationSuggestion> before = <String, CategorisationSuggestion>{};
    await _listRepository.updateItemsIfPresent<void>(_listId, (List<ShoppingItem> items) {
      for (final ShoppingItem item in items) {
        final CategorisationSuggestion? stored = item.suggestion;
        if (stored != null && itemIds.contains(item.id)) {
          before[item.id] = stored;
          item.suggestion = transition(stored);
        }
      }
    });
    return before;
  }

  /// Reassigns every item in category [from] to category [to] (used when a
  /// category is deleted or renamed — for a single list; cross-list
  /// reassignment is orchestrated by `CategoryRepository`, which calls this
  /// once per list).
  Future<void> reassignCategory({required String from, required String to}) {
    return _listRepository.updateItems<void>(_listId, (List<ShoppingItem> items) async {
      for (final ShoppingItem item in items) {
        if (item.categoryId == from) {
          item.categoryId = to;
          item.updatedAt = DateTime.now().toUtc();
          onLocalUpdate?.call(item);
        }
      }
    });
  }
}
