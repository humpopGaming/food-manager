import 'dart:async';

import 'package:flutter/widgets.dart';

import 'analytics_service.dart';

/// A part of the app the guided tour shines its spotlight on. Each one is marked in the widget
/// tree with [GuidedTourService.keyFor].
enum TourTarget {
  addList,
  firstList,
  addItem,
  newItem,
  editSheet,
  optionsMenu,
  categoriesRow,
  categories,
  settingsTab,
}

enum TourScreen { listsHome, list, any }

enum TourSource { firstLaunch, settings }

class TourStep {
  const TourStep({
    required this.id,
    required this.target,
    required this.screen,
    required this.title,
    required this.body,
    this.demoText,
  });

  /// Stable name used in analytics, never shown.
  final String id;
  final TourTarget target;
  final TourScreen screen;
  final String title;
  final String body;

  /// For a step on an input field: an example the tour types into it (see
  /// [GuidedTourService.typed]). It is cleared again when the step ends and never submitted.
  final String? demoText;
}

/// The tour works on the real screens: steps 4 to 8 add a real "Test item" to the open list, open
/// its real edit sheet, the real list options menu and the real Manage Categories page. The item is
/// deleted again when the tour ends (see [GuidedTourService.onEnd]).
const List<TourStep> tourSteps = <TourStep>[
  TourStep(
    id: 'add_list',
    target: TourTarget.addList,
    screen: TourScreen.listsHome,
    title: 'Start a list',
    body: 'Name a list for each shop here.',
    demoText: 'Test list',
  ),
  TourStep(
    id: 'your_lists',
    target: TourTarget.firstList,
    screen: TourScreen.listsHome,
    title: 'Your lists',
    body: 'Tap to open, or hold to edit.',
  ),
  TourStep(
    id: 'add_item',
    target: TourTarget.addItem,
    screen: TourScreen.list,
    title: 'Add items',
    body: 'Type what you need and tap +.',
    demoText: 'Test item',
  ),
  TourStep(
    id: 'your_item',
    target: TourTarget.newItem,
    screen: TourScreen.list,
    title: 'On your list',
    body: '• Tap to strike through\n• Swipe left to delete\n• Swipe right to collect\n• Hold to edit',
  ),
  TourStep(
    id: 'edit_item',
    target: TourTarget.editSheet,
    screen: TourScreen.list,
    title: 'Change an item',
    body: "• Change the item's name, category and quantity",
  ),
  TourStep(
    id: 'list_options',
    target: TourTarget.optionsMenu,
    screen: TourScreen.list,
    title: 'List options',
    body: 'Manage your list from here.',
  ),
  TourStep(
    id: 'manage_categories',
    target: TourTarget.categoriesRow,
    screen: TourScreen.list,
    title: 'Manage Categories',
    body: 'Next opens it, as a tap would.',
  ),
  TourStep(
    id: 'categories',
    target: TourTarget.categories,
    screen: TourScreen.list,
    title: 'Your categories',
    body: "Add your own, and drag them into your shop's order.",
  ),
  TourStep(
    id: 'settings',
    target: TourTarget.settingsTab,
    screen: TourScreen.any,
    title: 'Settings',
    body: 'Tips, Alexa and this tour, any time.',
  ),
];

/// Runs the guided tour: which step is showing ([current]), Next and Skip, and an analytics event
/// for the start, every step reached, and the finish or the step where the user skipped.
/// [GuidedTourLayer] draws it; `RootShellPage` moves to the screen each step needs.
class GuidedTourService {
  GuidedTourService(this._analytics, {this.steps = tourSteps});

  final AnalyticsService _analytics;
  final List<TourStep> steps;
  final ValueNotifier<TourStep?> current = ValueNotifier<TourStep?>(null);

  /// The current step's [TourStep.demoText] as typed so far, one letter at a time; empty otherwise.
  /// The screen holding the field copies it in while the step shows.
  final ValueNotifier<String> typed = ValueNotifier<String>('');
  Timer? _typing;
  final List<Future<void> Function()> _cleanups = <Future<void> Function()>[];
  static const Duration _letterTime = Duration(milliseconds: 70);
  final Map<TourTarget, GlobalKey> _keys = <TourTarget, GlobalKey>{};
  int _index = 0;
  Completer<void>? _done;

  /// 1-based, for "Step N of M".
  int get stepNumber => _index + 1;
  int get stepCount => steps.length;
  bool get isRunning => current.value != null;

  /// Marks where [target] is on screen. One widget at a time may carry it.
  GlobalKey keyFor(TourTarget target) => _keys.putIfAbsent(target, () => GlobalKey(debugLabel: 'tour-${target.name}'));

  /// Runs [cleanup] when the tour ends, finished or skipped (e.g. deleting the example item).
  void onEnd(Future<void> Function() cleanup) => _cleanups.add(cleanup);

  /// Starts the tour (or returns the one already running). Completes when it is finished or skipped.
  Future<void> start(TourSource source) {
    final Completer<void>? running = _done;
    if (running != null) return running.future;
    final Completer<void> done = _done = Completer<void>();
    unawaited(_analytics.tourStarted(source == TourSource.firstLaunch ? 'first_launch' : 'settings'));
    _show(0);
    return done.future;
  }

  void next() {
    if (!isRunning) return;
    if (_index + 1 < steps.length) {
      _show(_index + 1);
    } else {
      unawaited(_analytics.tourCompleted(stepCount));
      _end();
    }
  }

  /// Back to the previous step (the screens follow, closing what the later step opened).
  void back() {
    if (!isRunning || _index == 0) return;
    _show(_index - 1);
  }

  void skip() {
    if (!isRunning) return;
    unawaited(_analytics.tourSkipped(steps[_index].id, stepNumber, stepCount));
    _end();
  }

  void _show(int index) {
    _index = index;
    _stopTyping();
    current.value = steps[index];
    unawaited(_analytics.tourStep(steps[index].id, stepNumber, stepCount));
    final String? demo = steps[index].demoText;
    if (demo != null && demo.isNotEmpty) {
      _typing = Timer.periodic(_letterTime, (Timer timer) {
        typed.value = demo.substring(0, typed.value.length + 1);
        if (typed.value.length >= demo.length) timer.cancel();
      });
    }
  }

  void _stopTyping() {
    _typing?.cancel();
    _typing = null;
    typed.value = '';
  }

  void _end() {
    _stopTyping();
    current.value = null;
    final List<Future<void> Function()> cleanups = List<Future<void> Function()>.of(_cleanups);
    _cleanups.clear();
    for (final Future<void> Function() cleanup in cleanups) {
      unawaited(cleanup().catchError((Object _) {}));
    }
    _done?.complete();
    _done = null;
  }
}
