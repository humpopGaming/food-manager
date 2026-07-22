import 'package:uuid/uuid.dart';

import '../models/category.dart';
import 'json_store.dart';
import 'shopping_list_repository.dart';

/// CRUD + reorder for shopping-list categories, backed by `categories.json`
/// in the app's documents directory (seeded from the bundled asset on first
/// run). Mirrors `JsonCategoryService` from the original app.
class CategoryRepository {
  CategoryRepository(this._shoppingListRepository)
      : _store = JsonStore(
          fileName: 'categories.json',
          seedAssetPath: 'assets/data/categories.json',
        );

  static const Uuid _uuid = Uuid();

  final JsonStore _store;
  final ShoppingListRepository _shoppingListRepository;

  Future<List<Category>> getAllOrdered() async {
    final Map<String, dynamic> doc = await _store.read();
    final List<Category> categories = _categoriesOf(doc);
    categories.sort((Category a, Category b) => a.displayOrder.compareTo(b.displayOrder));
    return categories;
  }

  Future<Category> add(Category category) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<Category> categories = _categoriesOf(doc);
      final int maxOrder = categories.isEmpty
          ? -1
          : categories.map((Category c) => c.displayOrder).reduce((int a, int b) => a > b ? a : b);
      final Category added = Category(
        id: _uuid.v4(),
        name: category.name,
        displayOrder: maxOrder + 1,
        isSystemDefault: category.isSystemDefault,
        createdAt: category.createdAt,
      );
      categories.add(added);
      _writeBack(doc, categories);
      return added;
    });
  }

  /// Deletes [id], reassigning any shopping items in that category to
  /// Uncategorized. Throws [StateError] if [id] is the Uncategorized
  /// category itself (guarded a second time here even though the UI already
  /// blocks deleting the locked row, matching the original service's double
  /// guard).
  Future<void> delete(String id) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<Category> categories = _categoriesOf(doc);
      if (id == kUncategorizedId) {
        throw StateError('Cannot delete the Uncategorized category.');
      }
      categories.removeWhere((Category c) => c.id == id);
      _writeBack(doc, categories);
      await _shoppingListRepository.reassignCategory(from: id, to: kUncategorizedId);
    });
  }

  Future<void> rename(String id, String newName) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<Category> categories = _categoriesOf(doc);
      final Category target = categories.firstWhere((Category c) => c.id == id);
      target.name = newName;
      _writeBack(doc, categories);
    });
  }

  /// Replaces the entire category set (used when joining a shared household —
  /// research.md §6 — which replaces, not merges, local state).
  Future<void> replaceAll(List<Category> categories) {
    return _store.update((Map<String, dynamic> doc) async {
      _writeBack(doc, categories);
    });
  }

  /// Persists a new display order for every category, in the order given.
  Future<void> reorder(List<String> orderedIds) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<Category> categories = _categoriesOf(doc);
      for (int i = 0; i < orderedIds.length; i++) {
        categories.firstWhere((Category c) => c.id == orderedIds[i]).displayOrder = i;
      }
      _writeBack(doc, categories);
    });
  }

  List<Category> _categoriesOf(Map<String, dynamic> doc) {
    final List<dynamic> raw = doc['categories'] as List<dynamic>? ?? <dynamic>[];
    return raw.map((dynamic e) => Category.fromJson(e as Map<String, dynamic>)).toList();
  }

  void _writeBack(Map<String, dynamic> doc, List<Category> categories) {
    doc['categories'] = categories.map((Category c) => c.toJson()).toList();
  }
}
