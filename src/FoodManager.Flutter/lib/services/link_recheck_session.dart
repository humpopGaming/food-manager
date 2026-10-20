import 'dart:async';

import 'package:flutter/foundation.dart';

import 'alexa_connection_service.dart' show RetryTimerFactory;

/// Re-checks the Alexa link while the help page is open (spec 031), so a relink done in the Alexa
/// app is noticed without the user having to tap anything.
///
/// One check per [interval], at most [maxChecks] in a row (about two minutes), then it gives up
/// quietly. [resume] — called when the app returns to the foreground, the usual moment the user
/// comes back from the Alexa app — starts a fresh run with an immediate check. Nothing runs while
/// offline (it picks up again when the connection returns), two checks never overlap, and [stop]
/// ends the session for good. The check itself is [check], which must not throw into the UI; any
/// error it does throw is swallowed here, because the next tick is the retry.
class LinkRecheckSession {
  LinkRecheckSession({
    required Future<bool> Function() check,
    required ValueListenable<bool> isOffline,
    RetryTimerFactory? timer,
    this.interval = const Duration(seconds: 5),
    this.maxChecks = 24,
  })  : _check = check,
        _isOffline = isOffline,
        _timerFactory = timer ?? Timer.new;

  final Future<bool> Function() _check;
  final ValueListenable<bool> _isOffline;
  final RetryTimerFactory _timerFactory;
  final Duration interval;
  final int maxChecks;

  Timer? _timer;
  bool _stopped = false;
  bool _found = false;
  bool _inFlight = false;
  bool _listening = false;
  int _count = 0;

  /// Begins a run: the first check comes one [interval] from now (the page has just checked).
  void start() {
    if (_stopped) return;
    _count = 0;
    _listen();
    _arm();
  }

  /// The app is back in the foreground: start a fresh run and check now.
  void resume() {
    if (_stopped) return;
    _found = false;
    _count = 0;
    _timer?.cancel();
    _listen();
    if (_isOffline.value || _inFlight) return; // arms itself on reconnect / when the check ends
    unawaited(_run());
  }

  /// Ends the session: no further checks, whatever happens.
  void stop() {
    _stopped = true;
    _timer?.cancel();
    if (_listening) _isOffline.removeListener(_onConnectivity);
    _listening = false;
  }

  void dispose() => stop();

  void _listen() {
    if (_listening) return;
    _listening = true;
    _isOffline.addListener(_onConnectivity);
  }

  /// Offline stops the ticking; coming back online restarts it if the run is still going.
  void _onConnectivity() {
    if (_stopped || _isOffline.value) return;
    if (_found || _inFlight || _count >= maxChecks) return;
    if (_timer?.isActive ?? false) return;
    _arm();
  }

  void _arm() {
    _timer?.cancel();
    if (_stopped || _found || _count >= maxChecks) return;
    _timer = _timerFactory(interval, _onTick);
  }

  void _onTick() {
    if (_stopped || _inFlight) return;
    if (_isOffline.value) return; // _onConnectivity re-arms when the connection returns
    unawaited(_run());
  }

  Future<void> _run() async {
    _inFlight = true;
    _count++;
    try {
      _found = await _check();
    } catch (_) {
      _found = false; // the next tick is the retry
    } finally {
      _inFlight = false;
    }
    if (_stopped) return;
    if (_found) {
      stop();
      return;
    }
    _arm();
  }
}
