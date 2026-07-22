import 'package:uuid/uuid.dart';

import '../models/shopping_item.dart';
import 'duplicate_item_exception.dart';
import 'json_store.dart';

/// CRUD for shopping-list items, backed by `shopping-list.json` in the app's
/// documents directory (seeded from the bundled asset on first run). Mirrors
/// `JsonShoppingListService` from the original app.
class ShoppingListRepository {
  ShoppingListRepository()
      : _store = JsonStore(
          fileName: 'shopping-list.json',
          seedAssetPath: 'assets/data/shopping-list.json',
        );

  static const Uuid _uuid = Uuid();

  final JsonStore _store;

  /// Hooks called after each successful local mutation, wired by
  /// `AppServices` to `HouseholdSyncService`'s enqueue methods. Left unset
  /// (no-op) for a list that has never been shared — preserves FR-006 by
  /// construction, since nothing here ever touches the network directly.
  void Function(ShoppingItem item)? onLocalAdd;
  void Function(ShoppingItem item)? onLocalUpdate;
  void Function(String id)? onLocalDelete;

  Future<List<ShoppingItem>> getAll() async {
    final Map<String, dynamic> doc = await _store.read();
    return _itemsOf(doc);
  }

  /// Adds [item], assigning it a fresh id and timestamps. Throws
  /// [DuplicateItemException] if an item with the same name (case
  /// insensitive) is already on the list.
  Future<ShoppingItem> add(ShoppingItem item) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingItem> items = _itemsOf(doc);
      final bool exists = items.any(
        (ShoppingItem i) => i.name.toLowerCase() == item.name.toLowerCase(),
      );
      if (exists) {
        throw DuplicateItemException(item.name);
      }
      final DateTime now = DateTime.now().toUtc();
      final ShoppingItem added = ShoppingItem(
        id: _uuid.v4(),
        name: item.name,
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
      );
      items.add(added);
      _writeBack(doc, items);
      onLocalAdd?.call(added);
      return added;
    });
  }

  Future<void> update(ShoppingItem item) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingItem> items = _itemsOf(doc);
      final int index = items.indexWhere((ShoppingItem i) => i.id == item.id);
      if (index < 0) {
        throw StateError('Item ${item.id} not found.');
      }
      item.updatedAt = DateTime.now().toUtc();
      items[index] = item;
      _writeBack(doc, items);
      onLocalUpdate?.call(item);
    });
  }

  /// Applies an already-confirmed remote item (add or update) directly to
  /// the local store — bypasses [add]'s duplicate-name check since this is
  /// not a new local mutation, just a sync of another household member's
  /// already-applied change (User Story 3).
  Future<void> applyRemote(ShoppingItem item) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingItem> items = _itemsOf(doc);
      final int index = items.indexWhere((ShoppingItem i) => i.id == item.id);
      if (index >= 0) {
        items[index] = item;
      } else {
        items.add(item);
      }
      _writeBack(doc, items);
    });
  }

  /// Applies an already-confirmed remote delete directly to the local store.
  Future<void> applyRemoteDelete(String id) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingItem> items = _itemsOf(doc)..removeWhere((ShoppingItem i) => i.id == id);
      _writeBack(doc, items);
    });
  }

  Future<void> delete(String id) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingItem> items = _itemsOf(doc);
      items.removeWhere((ShoppingItem i) => i.id == id);
      _writeBack(doc, items);
      onLocalDelete?.call(id);
    });
  }

  Future<void> deletePurchased() {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingItem> items = _itemsOf(doc)..removeWhere((ShoppingItem i) => i.isPurchased);
      _writeBack(doc, items);
    });
  }

  /// Persists the full list in the given order (used after a drag reorder or
  /// recategorization).
  Future<void> saveAll(List<ShoppingItem> items) {
    return _store.update((Map<String, dynamic> doc) async {
      _writeBack(doc, items);
    });
  }

  /// Reassigns every item in category [from] to category [to] (used when a
  /// category is deleted).
  Future<void> reassignCategory({required String from, required String to}) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<ShoppingItem> items = _itemsOf(doc);
      for (final ShoppingItem item in items) {
        if (item.categoryId == from) {
          item.categoryId = to;
          item.updatedAt = DateTime.now().toUtc();
          onLocalUpdate?.call(item);
        }
      }
      _writeBack(doc, items);
    });
  }

  List<ShoppingItem> _itemsOf(Map<String, dynamic> doc) {
    final List<dynamic> raw = doc['items'] as List<dynamic>? ?? <dynamic>[];
    return raw.map((dynamic e) => ShoppingItem.fromJson(e as Map<String, dynamic>)).toList();
  }

  void _writeBack(Map<String, dynamic> doc, List<ShoppingItem> items) {
    doc['items'] = items.map((ShoppingItem i) => i.toJson()).toList();
  }
}
