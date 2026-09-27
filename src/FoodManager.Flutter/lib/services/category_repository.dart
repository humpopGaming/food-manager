import 'package:uuid/uuid.dart';

import '../models/category.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import 'duplicate_category_name_exception.dart';
import 'json_store.dart';
import 'list_repository.dart';

/// CRUD for the single global set of shopping-list categories (identity
/// only — FR-011), backed by `categories.json` in the app's documents
/// directory (seeded from the bundled asset on first run). Per-list display
/// order is delegated entirely to [ListRepository] (spec 006).
class CategoryRepository {
  CategoryRepository(this._listRepository)
      : _store = JsonStore(
          fileName: 'categories.json',
          seedAssetPath: 'assets/data/categories.json',
        );

  static const Uuid _uuid = Uuid();

  final JsonStore _store;
  final ListRepository _listRepository;

  Future<List<Category>> getAll() async {
    final Map<String, dynamic> doc = await _store.read();
    return _categoriesOf(doc);
  }

  /// Throws [DuplicateCategoryNameException] if a category with the same
  /// name (case-insensitive, trimmed) already exists.
  Future<Category> add(Category category) async {
    final Category added = await _store.update((Map<String, dynamic> doc) async {
      final List<Category> categories = _categoriesOf(doc);
      final bool exists = categories.any(
        (Category c) => c.name.trim().toLowerCase() == category.name.trim().toLowerCase(),
      );
      if (exists) {
        throw DuplicateCategoryNameException(category.name.trim());
      }
      final Category created = Category(
        id: _uuid.v4(),
        name: category.name,
        isSystemDefault: category.isSystemDefault,
        createdAt: category.createdAt,
      );
      categories.add(created);
      _writeBack(doc, categories);
      return created;
    });
    // Edge Case: a newly created global Category must appear on every list,
    // defaulting to the end of each list's own display order.
    await _listRepository.appendCategoryToAllLists(added.id);
    return added;
  }

  /// Deletes [id], reassigning any shopping items in that category to
  /// Uncategorized **across every Shopping List**, not only the one whose
  /// Manage Categories screen this was opened from (FR-017, Edge Case).
  /// Throws [StateError] if [id] is the Uncategorized category itself
  /// (guarded a second time here even though the UI already blocks deleting
  /// the locked row, matching the original service's double guard).
  Future<void> delete(String id) async {
    if (id == kUncategorizedId) {
      throw StateError('Cannot delete the Uncategorized category.');
    }
    await _store.update((Map<String, dynamic> doc) async {
      final List<Category> categories = _categoriesOf(doc);
      categories.removeWhere((Category c) => c.id == id);
      _writeBack(doc, categories);
    });
    await _reassignAcrossAllLists(from: id, to: kUncategorizedId);
  }

  /// Applies the Customize Category Sheet's committed changes (name, icon,
  /// color — STITCH-HANDOVER.md §11/§12). Each param only overwrites the
  /// field it carries; omit a param to leave that field untouched.
  Future<void> update(String id, {String? name, String? icon, String? color}) {
    return _store.update((Map<String, dynamic> doc) async {
      final List<Category> categories = _categoriesOf(doc);
      final Category target = categories.firstWhere((Category c) => c.id == id);
      if (name != null) target.name = name;
      if (icon != null) target.icon = icon;
      if (color != null) target.color = color;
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

  /// Reassigns every item currently in category [from] to category [to],
  /// iterating every list this device has — not just one previously-injected
  /// list — so a global Category change is reflected everywhere it applies.
  Future<void> _reassignAcrossAllLists({required String from, required String to}) async {
    final List<ShoppingList> lists = await _listRepository.getAllOrdered();
    for (final ShoppingList list in lists) {
      await _listRepository.updateItems<void>(list.id, (List<ShoppingItem> items) async {
        for (final ShoppingItem item in items) {
          if (item.categoryId == from) {
            item.categoryId = to;
            item.updatedAt = DateTime.now().toUtc();
          }
        }
      });
    }
  }

  List<Category> _categoriesOf(Map<String, dynamic> doc) {
    final List<dynamic> raw = doc['categories'] as List<dynamic>? ?? <dynamic>[];
    return raw.map((dynamic e) => Category.fromJson(e as Map<String, dynamic>)).toList();
  }

  void _writeBack(Map<String, dynamic> doc, List<Category> categories) {
    doc['categories'] = categories.map((Category c) => c.toJson()).toList();
  }
}
