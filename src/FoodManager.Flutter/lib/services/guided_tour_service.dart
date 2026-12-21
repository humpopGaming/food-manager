import 'dart:async';

import 'package:flutter/widgets.dart';

import 'analytics_service.dart';

/// A part of the app the guided tour shines its spotlight on. Each one is marked in the widget
/// tree with [GuidedTourService.keyFor].
enum TourTarget { addList, firstList, addItem, items, listOptions, settingsTab }

/// Which screen of the My Lists tab a step needs: the shell opens or closes a list to get there.
enum TourScreen { listsHome, list, any }

enum TourSource { firstLaunch, settings }

class TourStep {
  const TourStep({required this.id, required this.target, required this.screen, required this.title, required this.body});

  /// Stable name used in analytics, never shown.
  final String id;
  final TourTarget target;
  final TourScreen screen;
  final String title;
  final String body;
}

const List<TourStep> tourSteps = <TourStep>[
  TourStep(
    id: 'add_list',
    target: TourTarget.addList,
    screen: TourScreen.listsHome,
    title: 'Start a list',
    body: 'Make a list for each shop. Give it a name here and tap Create.',
  ),
  TourStep(
    id: 'your_lists',
    target: TourTarget.firstList,
    screen: TourScreen.listsHome,
    title: 'Your lists',
    body: 'Tap a list to open it. Press and hold it to rename it, change its colour or share it, '
        'and drag the handle to put your lists in order.',
  ),
  TourStep(
    id: 'add_item',
    target: TourTarget.addItem,
    screen: TourScreen.list,
    title: 'Add items',
    body: 'Type what you need and tap +. Food Manager puts it in the right category for you, even offline.',
  ),
  TourStep(
    id: 'items',
    target: TourTarget.items,
    screen: TourScreen.list,
    title: 'Shop at a glance',
    body: "Tap an item to strike it through, swipe right once it's in your trolley, and swipe left to "
        'delete. Press and hold an item to edit it or move it to another category.',
  ),
  TourStep(
    id: 'list_options',
    target: TourTarget.listOptions,
    screen: TourScreen.list,
    title: 'List options',
    body: 'Create and order your categories, share the list with your household, and connect Alexa to '
        'add items by voice.',
  ),
  TourStep(
    id: 'settings',
    target: TourTarget.settingsTab,
    screen: TourScreen.any,
    title: 'Settings',
    body: 'Turn tips on or off, connect Alexa, and take this tour again whenever you like.',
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
  final Map<TourTarget, GlobalKey> _keys = <TourTarget, GlobalKey>{};
  int _index = 0;
  Completer<void>? _done;

  /// 1-based, for "Step N of M".
  int get stepNumber => _index + 1;
  int get stepCount => steps.length;
  bool get isRunning => current.value != null;

  /// Marks where [target] is on screen. One widget at a time may carry it.
  GlobalKey keyFor(TourTarget target) =>
      _keys.putIfAbsent(target, () => GlobalKey(debugLabel: 'tour-${target.name}'));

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

  void skip() {
    if (!isRunning) return;
    unawaited(_analytics.tourSkipped(steps[_index].id, stepNumber, stepCount));
    _end();
  }

  void _show(int index) {
    _index = index;
    current.value = steps[index];
    unawaited(_analytics.tourStep(steps[index].id, stepNumber, stepCount));
  }

  void _end() {
    current.value = null;
    _done?.complete();
    _done = null;
  }
}
