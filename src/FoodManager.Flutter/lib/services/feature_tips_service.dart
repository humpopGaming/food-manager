import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A feature a tip can teach. Using it (or closing its tip) retires the tip for good.
enum AppFeature {
  editList,
  createList,
  strikeThrough,
  deleteItem,
  editItem,
  manageCategories,
  shareList,
  voice,
  reorderCategories,
}

enum TipScreen { listsHome, list, categories }

class FeatureTip {
  const FeatureTip({required this.feature, required this.screen, required this.text, this.needsItems = false});

  final AppFeature feature;
  final TipScreen screen;
  final String text;

  /// Only makes sense on a list that has items to try it on.
  final bool needsItems;
}

/// In the order they are offered on each screen.
const List<FeatureTip> featureTips = <FeatureTip>[
  FeatureTip(
    feature: AppFeature.editList,
    screen: TipScreen.listsHome,
    text: 'Press and hold a list to rename it, change its colour or share it.',
  ),
  FeatureTip(
    feature: AppFeature.createList,
    screen: TipScreen.listsHome,
    text: 'Shopping somewhere else too? Name a new list above and tap Create.',
  ),
  FeatureTip(
    feature: AppFeature.strikeThrough,
    screen: TipScreen.list,
    needsItems: true,
    text: 'Tap an item to strike it through.',
  ),
  FeatureTip(
    feature: AppFeature.deleteItem,
    screen: TipScreen.list,
    needsItems: true,
    text: 'Swipe an item left to delete it. Undo brings it back.',
  ),
  FeatureTip(
    feature: AppFeature.editItem,
    screen: TipScreen.list,
    needsItems: true,
    text: 'Press and hold an item to edit it or move it to another category.',
  ),
  FeatureTip(
    feature: AppFeature.manageCategories,
    screen: TipScreen.list,
    text: 'Create your own categories: tap the three dots at the top, then Manage Categories.',
  ),
  FeatureTip(
    feature: AppFeature.shareList,
    screen: TipScreen.list,
    text: 'Shop together: share this list from the three dots at the top.',
  ),
  FeatureTip(
    feature: AppFeature.voice,
    screen: TipScreen.list,
    text: 'Add items by voice: connect Alexa from the three dots at the top.',
  ),
  FeatureTip(
    feature: AppFeature.reorderCategories,
    screen: TipScreen.categories,
    text: 'Hold a category and drag it to match the order you walk round the shop.',
  ),
];

/// Tips for features the user has never used, one per screen, a different one each time the app
/// opens. Using a feature retires its tip; closing a tip turns tips off (Settings turns them back
/// on). Stored on the phone only; no network.
class FeatureTipsService extends ChangeNotifier {
  static const String _enabledKey = 'tips_enabled';
  static const String _doneKey = 'tips_done';
  static const String _launchKey = 'tips_launches';

  bool _enabled = true;
  bool _hydrated = false;

  /// How many times the app has started; picks which tip this launch shows, so it changes from
  /// one launch to the next but stays the same while the app is open.
  int _launch = 0;
  final Set<String> _done = <String>{};

  bool get enabled => _enabled;

  /// Reads the stored state. Until then no tip is offered.
  Future<void> hydrate() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_enabledKey) ?? true;
    _done
      ..clear()
      ..addAll(prefs.getStringList(_doneKey) ?? const <String>[]);
    _launch = prefs.getInt(_launchKey) ?? 0;
    await prefs.setInt(_launchKey, _launch + 1);
    _hydrated = true;
    notifyListeners();
  }

  /// The tip to show on [screen] now, or null. [skip] leaves out features that don't apply here
  /// (Alexa when already connected).
  FeatureTip? tipFor(TipScreen screen, {bool hasItems = false, Set<AppFeature> skip = const <AppFeature>{}}) {
    if (!_hydrated || !_enabled) return null;
    final List<FeatureTip> open = <FeatureTip>[
      for (final FeatureTip tip in featureTips)
        if (tip.screen == screen &&
            !_done.contains(tip.feature.name) &&
            !skip.contains(tip.feature) &&
            (hasItems || !tip.needsItems))
          tip,
    ];
    if (open.isEmpty) return null;
    return open[_launch % open.length];
  }

  /// The user has used [feature]: its tip never shows again.
  Future<void> markUsed(AppFeature feature) => _retire(feature);

  /// The user closed a tip: that closes the tips altogether. Settings turns them back on.
  Future<void> closeTips() => setEnabled(false);

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    notifyListeners();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
  }

  Future<void> _retire(AppFeature feature) async {
    if (!_done.add(feature.name)) return;
    notifyListeners();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_doneKey, _done.toList());
  }
}
