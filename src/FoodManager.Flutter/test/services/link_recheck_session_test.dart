import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/link_recheck_session.dart';

/// Spec 031 (T010): while the help page is open it re-checks the Alexa link every few seconds, a
/// bounded number of times, again when the app comes back to the foreground, and never while
/// offline or after the page closes.

class _ManualTimer implements Timer {
  _ManualTimer(this.delay, this.callback);
  final Duration delay;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;

  void fire() {
    fired = true;
    callback();
  }

  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled && !fired;
  @override
  int get tick => fired ? 1 : 0;
}

void main() {
  late List<_ManualTimer> timers;
  late int checks;
  late List<bool> results; // popped per check; empty means "not linked"
  late ValueNotifier<bool> offline;
  Completer<bool>? gate;

  setUp(() {
    timers = <_ManualTimer>[];
    checks = 0;
    results = <bool>[];
    offline = ValueNotifier<bool>(false);
    gate = null;
  });
  tearDown(() => offline.dispose());

  LinkRecheckSession build({int maxChecks = 24}) => LinkRecheckSession(
        check: () async {
          checks++;
          if (gate != null) return gate!.future;
          return results.isEmpty ? false : results.removeAt(0);
        },
        isOffline: offline,
        timer: (Duration d, void Function() cb) {
          final _ManualTimer t = _ManualTimer(d, cb);
          timers.add(t);
          return t;
        },
        maxChecks: maxChecks,
      );

  _ManualTimer active() => timers.lastWhere((_ManualTimer t) => t.isActive);
  Future<void> tick() async {
    active().fire();
    await Future<void>.delayed(Duration.zero);
  }

  test('start() waits one interval (5 s) before the first check', () async {
    build().start();

    expect(checks, 0);
    expect(timers.single.delay, const Duration(seconds: 5));
  });

  test('checks every 5 s, and the 24th check is the last', () async {
    build().start();

    for (int i = 0; i < 24; i++) {
      await tick();
    }

    expect(checks, 24);
    expect(timers.where((_ManualTimer t) => t.isActive), isEmpty, reason: 'gave up after the cap');
    expect(timers.every((_ManualTimer t) => t.delay == const Duration(seconds: 5)), isTrue);
  });

  test('stops at the first check that finds the link', () async {
    results = <bool>[false, false, true];
    build().start();

    await tick();
    await tick();
    await tick();

    expect(checks, 3);
    expect(timers.where((_ManualTimer t) => t.isActive), isEmpty);
  });

  test('resume() after giving up resets the count and checks straight away', () async {
    final LinkRecheckSession s = build(maxChecks: 2)..start();
    await tick();
    await tick();
    expect(checks, 2);
    expect(timers.where((_ManualTimer t) => t.isActive), isEmpty);

    s.resume();
    await Future<void>.delayed(Duration.zero);

    expect(checks, 3, reason: 'immediate check on returning to the app');
    await tick();
    expect(checks, 4);
    expect(timers.where((_ManualTimer t) => t.isActive), isEmpty, reason: 'a fresh cap of 2: one used by resume, one by the tick');
  });

  test('resume() mid-run restarts the interval, not a second parallel timer', () async {
    final LinkRecheckSession s = build()..start();
    await tick();

    s.resume();
    await Future<void>.delayed(Duration.zero);

    expect(timers.where((_ManualTimer t) => t.isActive), hasLength(1));
  });

  test('resume() that finds the link ends the session', () async {
    results = <bool>[true];
    final LinkRecheckSession s = build()..start();

    s.resume();
    await Future<void>.delayed(Duration.zero);

    expect(checks, 1);
    expect(timers.where((_ManualTimer t) => t.isActive), isEmpty);
  });

  test('stop() cancels the timer; a stale tick and a later resume do nothing', () async {
    final LinkRecheckSession s = build()..start();
    final _ManualTimer pending = timers.single;

    s.stop();
    pending.fire();
    s.resume();
    await Future<void>.delayed(Duration.zero);

    expect(pending.cancelled, isTrue);
    expect(checks, 0);
    expect(timers.where((_ManualTimer t) => t.isActive), isEmpty);
  });

  test('no check runs while offline; checking picks up again when the connection returns', () async {
    build().start();
    offline.value = true;

    active().fire();
    await Future<void>.delayed(Duration.zero);
    expect(checks, 0);
    expect(timers.where((_ManualTimer t) => t.isActive), isEmpty, reason: 'not spinning a timer while offline');

    offline.value = false;
    await Future<void>.delayed(Duration.zero);
    expect(timers.where((_ManualTimer t) => t.isActive), hasLength(1));
    await tick();
    expect(checks, 1);
  });

  test('resume() while offline does not check, and the first check follows the return of the connection', () async {
    final LinkRecheckSession s = build()..start();
    offline.value = true;

    s.resume();
    await Future<void>.delayed(Duration.zero);
    expect(checks, 0);

    offline.value = false;
    await Future<void>.delayed(Duration.zero);
    await tick();
    expect(checks, 1);
  });

  test('never two checks in flight: a tick or resume during one waits for it', () async {
    gate = Completer<bool>();
    final LinkRecheckSession s = build()..start();
    active().fire(); // check 1, still running
    await Future<void>.delayed(Duration.zero);
    expect(checks, 1);

    s.resume();
    await Future<void>.delayed(Duration.zero);
    expect(checks, 1, reason: 'resume does not start a second check');

    gate!.complete(false);
    await Future<void>.delayed(Duration.zero);
    expect(timers.where((_ManualTimer t) => t.isActive), hasLength(1), reason: 'the next check is scheduled once the first finishes');
  });

  test('dispose() cancels everything and stops listening to connectivity', () async {
    final LinkRecheckSession s = build()..start();

    s.dispose();
    offline.value = true;
    offline.value = false;
    await Future<void>.delayed(Duration.zero);

    expect(timers.where((_ManualTimer t) => t.isActive), isEmpty);
    expect(checks, 0);
  });

  test('a check that throws does not break the session', () async {
    int calls = 0;
    final LinkRecheckSession s = LinkRecheckSession(
      check: () async {
        calls++;
        if (calls == 1) throw StateError('boom');
        return false;
      },
      isOffline: offline,
      timer: (Duration d, void Function() cb) {
        final _ManualTimer t = _ManualTimer(d, cb);
        timers.add(t);
        return t;
      },
    )..start();

    await tick();
    await tick();

    expect(calls, 2);
    s.dispose();
  });
}
