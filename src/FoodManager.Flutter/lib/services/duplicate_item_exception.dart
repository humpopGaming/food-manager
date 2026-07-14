/// Thrown when adding a shopping item whose name (case-insensitive) already
/// exists on the list.
class DuplicateItemException implements Exception {
  DuplicateItemException(this.itemName);

  final String itemName;

  @override
  String toString() => 'An item named "$itemName" is already on the list.';
}
