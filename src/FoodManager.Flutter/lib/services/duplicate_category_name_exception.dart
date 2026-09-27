/// Thrown when creating a category whose name (case-insensitive, trimmed)
/// already exists.
class DuplicateCategoryNameException implements Exception {
  DuplicateCategoryNameException(this.categoryName);

  final String categoryName;

  @override
  String toString() => 'A category named "$categoryName" already exists.';
}
