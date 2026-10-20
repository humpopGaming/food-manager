import '../models/shopping_list.dart';
import 'household_repository.dart' show VoiceLinkStatus;

/// The account's Alexa voice list lives on the server and belongs to a *device* that is a member
/// of its household. After a reinstall, a data clear or a new phone the account is still linked
/// and still names that list, but this phone has no list bound to it: Alexa keeps adding items the
/// app can never show (issue #93). This is that situation, and what the user needs to be told.
class VoiceListGap {
  const VoiceListGap({required this.listName});

  /// The server's name for the voice list, or a neutral fallback when it did not send one.
  final String listName;

  /// Non-null when Alexa is linked and the signed-in account's voice list is not one of [lists].
  ///
  /// A stale [status] (the last refresh failed) is never a gap: it may be out of date, and a user
  /// must not be told to act on something that may not be true.
  static VoiceListGap? of(VoiceLinkStatus? status, List<ShoppingList> lists) {
    if (status == null || status.isStale || !status.alexaLinked || !status.signedIn) {
      return null;
    }
    final String? designated = status.designatedHouseholdId;
    if (designated == null) {
      return null;
    }
    if (lists.any((ShoppingList l) => l.householdId == designated)) {
      return null;
    }
    final String? name = status.designatedListName;
    return VoiceListGap(listName: (name == null || name.trim().isEmpty) ? 'your Alexa list' : name);
  }
}
