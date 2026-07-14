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

/// App settings persisted via [SharedPreferences], mirroring the key names
/// used by `AppSettingsService` (MAUI `Preferences`) in the original app.
class SettingsService {
  static const String _autoDeleteKey = 'auto_delete_minutes';
  static const String _listItemSizeKey = 'list_item_size';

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
    return ListItemSize.values.firstWhere(
      (ListItemSize v) => v.name == stored,
      orElse: () => ListItemSize.medium,
    );
  }

  Future<void> setListItemSize(ListItemSize value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_listItemSizeKey, value.name);
  }
}
