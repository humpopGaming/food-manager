import 'dart:async';

import 'package:flutter/widgets.dart';

import 'analytics_service.dart';

/// A part of the app the guided tour shines its spotlight on. Each one is marked in the widget
/// tree with [GuidedTourService.keyFor].
enum TourTarget { addList, firstList, addItem, newItem, editSheet, optionsMenu, categories, settingsTab }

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

/// The tour works on the real screens: steps 4 to 7 add a real "Test item" to the open list, open
/// its real edit sheet, the real list options menu and the real Manage Categories page. The item is
/// deleted again when the tour ends (see [GuidedTourService.onEnd]).
const List<TourStep> tourSteps = <TourStep>[
  TourStep(
    id: 'add_list',
    target: TourTarget.addList,
    screen: TourScreen.listsHome,
    title: 'Start a list',
    body: 'Make a list for each shop. Give it a name here and tap Create.',
    demoText: 'Test list',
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
    body: 'Type what you need and tap +.',
    demoText: 'Test item',
  ),
  TourStep(
    id: 'your_item',
    target: TourTarget.newItem,
    screen: TourScreen.list,
    title: 'On your list',
    body: 'Groceries go into the right category as you add them, worked out on your phone. Tap an item to '
        "strike it through, swipe right once it's in your trolley, and swipe left to delete.",
  ),
  TourStep(
    id: 'edit_item',
    target: TourTarget.editSheet,
    screen: TourScreen.list,
    title: 'Change an item',
    body: 'Press and hold an item to change its name, quantity, note or category. Move it to another '
        'category and Food Manager remembers next time.',
  ),
  TourStep(
    id: 'list_options',
    target: TourTarget.optionsMenu,
    screen: TourScreen.list,
    title: 'List options',
    body: 'The three dots at the top of a list open this menu: your categories, sharing the list with '
        'your household, and Alexa.',
  ),
  TourStep(
    id: 'categories',
    target: TourTarget.categories,
    screen: TourScreen.list,
    title: 'Your categories',
    body: 'Add your own at the top. Hold a category and drag it to match the way you walk round the '
        'shop, or hold it still to change its icon and colour.',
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
