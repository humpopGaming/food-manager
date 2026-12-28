import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/recipe_filters.dart';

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

/// The four one-time onboarding milestones tracked by `OnboardingMilestoneTracker`
/// (spec 018 FR-009).
enum OnboardingMilestoneKey { firstLaunch, firstList, firstItem, fifthItem }

/// Dark mode is built but hidden for the initial launch: while false the app is
/// always light (`MaterialApp.themeMode` ignores any stored preference, even a
/// previously saved "dark") and the Settings "Appearance" card is not shown.
/// Flip to true to bring the toggle and the system-following default back.
const bool kDarkModeEnabled = false;

/// App settings persisted via [SharedPreferences], mirroring the key names
/// used by `AppSettingsService` (MAUI `Preferences`) in the original app.
class SettingsService {
  static const String _autoDeleteKey = 'auto_delete_minutes';
  static const String _listItemSizeKey = 'list_item_size';
  static const String _themeModeKey = 'theme_mode';

  /// When the paid entitlement lapses (premium plan, phase 1); absent for a free user. A cache of
  /// what the purchase provider last confirmed, so ads stay hidden offline for a paying user.
  static const String _premiumUntilKey = 'premium_until';

  static const String _cookForCountKey = 'cook_for_count';
  static const String _recipeListKey = 'recipe_default_list_id';
  static const String _recipeFiltersKey = 'recipe_filters';
  static const String _suggestionsEnabledKey = 'suggestions_enabled';
  static const String _suggestionCountKey = 'suggestion_count';

  /// Anonymous usage analytics (spec 012, FR-038/FR-039). Collection defaults **on**; the
  /// first-run one-line disclosure is shown once, tracked by [_analyticsDisclosureSeenKey].
  static const String _analyticsEnabledKey = 'analytics_enabled';
  static const String _shareCategorisationNamesKey = 'share_categorisation_names';
  static const String _analyticsDisclosureSeenKey = 'analytics_disclosure_seen';

  /// The first-launch offer of the guided tour (`showFirstLaunchIntro`) has been made: it is made once.
  static const String _onboardingTourSeenKey = 'onboarding_tour_seen';

  /// Onboarding-milestone timestamps (spec 018 FR-009) — each set at most once, by
  /// `OnboardingMilestoneTracker`, to detect first-occurrence and compute inter-milestone
  /// timing. `_onboardingTotalItemsAddedKey` is a running counter used only to detect the
  /// 5th-item threshold; it is never itself an analytics parameter.
  static const String _onboardingTotalItemsAddedKey = 'onboarding_total_items_added';

  /// Live view of the list item size, kept in sync with persisted storage.
  /// The shopping list and category pages stay alive in an `IndexedStack`,
  /// so they listen to this instead of re-reading prefs on tab switch.
  final ValueNotifier<ListItemSize> itemSizeNotifier = ValueNotifier<ListItemSize>(ListItemSize.medium);

  /// Dark mode preference. Defaults to [ThemeMode.system] — the app follows
  /// the device's light/dark setting until the user explicitly overrides it
  /// via the Settings toggle, at which point that choice is persisted and
  /// used on every subsequent launch (no separate "reset to system"
  /// affordance was asked for). `main.dart` hydrates this once at startup
  /// (before the first frame, so `MaterialApp.themeMode` never flashes the
  /// wrong theme) and rebuilds `MaterialApp` on every change.
  final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);

  Future<ThemeMode> getThemeMode() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? stored = prefs.getString(_themeModeKey);
    final ThemeMode value = ThemeMode.values.firstWhere(
      (ThemeMode v) => v.name == stored,
      orElse: () => ThemeMode.system,
    );
    themeModeNotifier.value = value;
    return value;
  }

  Future<void> setThemeMode(ThemeMode value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, value.name);
    themeModeNotifier.value = value;
  }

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

  /// "Help improve categorisation" (spec 033): sends the names of Items Categorisation got wrong or
  /// was not sure about. Off until the user turns it on.
  Future<bool> getShareCategorisationNames() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_shareCategorisationNamesKey) ?? false;
  }

  Future<void> setShareCategorisationNames(bool value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_shareCategorisationNamesKey, value);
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

  /// Whether to show the onboarding tour now: true once, on a fresh install, and recorded as shown
  /// at the same time so it never comes back (Settings can still replay it). Someone who already
  /// used the app before the tour existed has acknowledged the analytics notice, so an update never
  /// interrupts them with it.
  Future<bool> claimOnboardingTour() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_onboardingTourSeenKey) ?? false) return false;
    await prefs.setBool(_onboardingTourSeenKey, true);
    return !(prefs.getBool(_analyticsDisclosureSeenKey) ?? false);
  }

  static String _onboardingMilestoneKey(OnboardingMilestoneKey key) => 'onboarding_milestone_${key.name}_at';

  /// Null until this milestone has fired once (first-occurrence detection).
  Future<DateTime?> getOnboardingMilestoneAt(OnboardingMilestoneKey key) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? stored = prefs.getString(_onboardingMilestoneKey(key));
    return stored == null ? null : DateTime.tryParse(stored);
  }

  Future<void> setOnboardingMilestoneAt(OnboardingMilestoneKey key, DateTime value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_onboardingMilestoneKey(key), value.toUtc().toIso8601String());
  }

  Future<int> getOnboardingTotalItemsAdded() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_onboardingTotalItemsAddedKey) ?? 0;
  }

  Future<void> setOnboardingTotalItemsAdded(int value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_onboardingTotalItemsAddedKey, value);
  }

  /// Smart item suggestions in the add bar (premium `Feature.listPrediction`, #77). On by default;
  /// the user can switch them off, or choose how many chips to show (0 to [maxSuggestionCount]).
  static const int defaultSuggestionCount = 5;
  static const int maxSuggestionCount = 10;

  Future<bool> getSuggestionsEnabled() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_suggestionsEnabledKey) ?? true;
  }

  Future<void> setSuggestionsEnabled(bool value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_suggestionsEnabledKey, value);
  }

  Future<int> getSuggestionCount() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return (prefs.getInt(_suggestionCountKey) ?? defaultSuggestionCount).clamp(0, maxSuggestionCount);
  }

  Future<void> setSuggestionCount(int value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_suggestionCountKey, value.clamp(0, maxSuggestionCount));
  }

  /// "I usually cook for N" (default 2), shared by Recipes (how many servings a recipe opens
  /// scaled to) and, later, the Meal Planner (#76, #75).
  static const int defaultCookForCount = 2;
  static const int maxCookForCount = 12;

  Future<int> getCookForCount() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return (prefs.getInt(_cookForCountKey) ?? defaultCookForCount).clamp(1, maxCookForCount);
  }

  Future<void> setCookForCount(int value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_cookForCountKey, value.clamp(1, maxCookForCount));
  }

  /// The Shopping List that "Add to shopping list" on a recipe sends to, once the user has chosen
  /// one. Null until they do; the caller checks it still exists.
  Future<String?> getRecipeDefaultListId() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(_recipeListKey);
  }

  Future<void> setRecipeDefaultListId(String? listId) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (listId == null) {
      await prefs.remove(_recipeListKey);
    } else {
      await prefs.setString(_recipeListKey, listId);
    }
  }

  /// The Recipes Browse filters, kept on the device so they are still on next visit.
  Future<RecipeFilters> getRecipeFilters() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return RecipeFilters.decode(prefs.getString(_recipeFiltersKey));
  }

  Future<void> setRecipeFilters(RecipeFilters value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (value.isEmpty) {
      await prefs.remove(_recipeFiltersKey);
    } else {
      await prefs.setString(_recipeFiltersKey, value.encode());
    }
  }

  Future<DateTime?> getPremiumUntil() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? stored = prefs.getString(_premiumUntilKey);
    return stored == null ? null : DateTime.tryParse(stored);
  }

  Future<void> setPremiumUntil(DateTime? value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(_premiumUntilKey);
    } else {
      await prefs.setString(_premiumUntilKey, value.toUtc().toIso8601String());
    }
  }
}
