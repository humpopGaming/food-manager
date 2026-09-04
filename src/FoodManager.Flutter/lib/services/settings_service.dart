import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How long a checked-off item stays on the list before it's auto-deleted.
enum AutoDeleteMinutes { five, ten, twenty, thirty }

extension AutoDeleteMinutesValue on AutoDeleteMinutes {
  int get minutes => switch (this) {
        AutoDeleteMinutes.five => 5,
        AutoDeleteMinutes.ten => 10,
        AutoDeleteMinutes.twenty => 20,
        AutoDeleteMinutes.thirty => 30,
      };

  String get label => '$minutes minutes';
}

/// Row density for the shopping list.
enum ListItemSize { small, medium, large }

extension ListItemSizeLabel on ListItemSize {
  String get label => switch (this) {
        ListItemSize.small => 'Small',
        ListItemSize.medium => 'Medium',
        ListItemSize.large => 'Large',
      };
}

/// Row-content dimensions for a given [ListItemSize]. Row height is never
/// set directly — it falls out of `verticalPadding * 2 + tallest of
/// (checkboxSize, name + note text stack)`, same as the vertical padding +
/// content approach used by the MAUI item template.
class ItemSizeSpec {
  const ItemSizeSpec({
    required this.verticalPadding,
    required this.checkboxSize,
    required this.nameFontSize,
    required this.noteFontSize,
    required this.gap,
  });

  final double verticalPadding;
  final double checkboxSize;
  final double nameFontSize;
  final double noteFontSize;
  final double gap;
}

extension ListItemSizeSpecValue on ListItemSize {
  ItemSizeSpec get spec => switch (this) {
        ListItemSize.small =>
          const ItemSizeSpec(verticalPadding: 8, checkboxSize: 18, nameFontSize: 14, noteFontSize: 12, gap: 10),
        ListItemSize.medium =>
          const ItemSizeSpec(verticalPadding: 11, checkboxSize: 21, nameFontSize: 15, noteFontSize: 12.5, gap: 12),
        ListItemSize.large =>
          const ItemSizeSpec(verticalPadding: 15, checkboxSize: 24, nameFontSize: 16, noteFontSize: 13, gap: 14),
      };
}

/// App settings persisted via [SharedPreferences], mirroring the key names
/// used by `AppSettingsService` (MAUI `Preferences`) in the original app.
class SettingsService {
  static const String _autoDeleteKey = 'auto_delete_minutes';
  static const String _listItemSizeKey = 'list_item_size';

  /// Anonymous usage analytics (spec 012, FR-038/FR-039). Collection defaults **on**; the
  /// first-run one-line disclosure is shown once, tracked by [_analyticsDisclosureSeenKey].
  static const String _analyticsEnabledKey = 'analytics_enabled';
  static const String _analyticsDisclosureSeenKey = 'analytics_disclosure_seen';

  /// Live view of the list item size, kept in sync with persisted storage.
  /// The shopping list and category pages stay alive in an `IndexedStack`,
  /// so they listen to this instead of re-reading prefs on tab switch.
  final ValueNotifier<ListItemSize> itemSizeNotifier = ValueNotifier<ListItemSize>(ListItemSize.medium);

  Future<AutoDeleteMinutes> getAutoDeleteMinutes() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? stored = prefs.getString(_autoDeleteKey);
    return AutoDeleteMinutes.values.firstWhere(
      (AutoDeleteMinutes v) => v.name == stored,
      orElse: () => AutoDeleteMinutes.ten,
    );
  }

  Future<void> setAutoDeleteMinutes(AutoDeleteMinutes value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_autoDeleteKey, value.name);
  }

  Future<ListItemSize> getListItemSize() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? stored = prefs.getString(_listItemSizeKey);
    final ListItemSize value = ListItemSize.values.firstWhere(
      (ListItemSize v) => v.name == stored,
      orElse: () => ListItemSize.medium,
    );
    itemSizeNotifier.value = value;
    return value;
  }

  Future<void> setListItemSize(ListItemSize value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_listItemSizeKey, value.name);
    itemSizeNotifier.value = value;
  }

  /// Whether anonymous usage analytics may be collected. Defaults to **true** (FR-039).
  Future<bool> getAnalyticsEnabled() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_analyticsEnabledKey) ?? true;
  }

  Future<void> setAnalyticsEnabled(bool value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_analyticsEnabledKey, value);
  }

  /// Whether the first-run analytics disclosure has been acknowledged. Defaults to **false**.
  Future<bool> getAnalyticsDisclosureSeen() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_analyticsDisclosureSeenKey) ?? false;
  }

  Future<void> setAnalyticsDisclosureSeen(bool value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_analyticsDisclosureSeenKey, value);
  }
}
