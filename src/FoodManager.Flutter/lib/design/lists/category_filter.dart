// App redesign (Stitch, spec 014): the Shopping List screen's category
// filter state — either "All" or one specific category id. A tiny value
// type rather than a bare nullable `String?` so `isAll`/`categoryId` read
// clearly at call sites and the "all" case can't be confused with "no
// category chosen yet" (there's no such state — the screen always has a
// selection, defaulting to all).
library;

class CategoryFilter {
  const CategoryFilter.all() : categoryId = null;
  const CategoryFilter.category(String id) : categoryId = id;

  /// Null means "All".
  final String? categoryId;

  bool get isAll => categoryId == null;

  @override
  bool operator ==(Object other) =>
      other is CategoryFilter && other.categoryId == categoryId;

  @override
  int get hashCode => categoryId.hashCode;
}
