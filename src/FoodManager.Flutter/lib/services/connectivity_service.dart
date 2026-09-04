import 'dart:async';
import 'dart:io' show Platform;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// Seam between [ConnectivityService] and the real `connectivity_plus` plugin, so tests inject
/// a fake instead of driving platform channels (same shape as `SecureKeyValueStore`). A
/// `flutter test` run must never reach the real probe — `connectivity_plus` has no method-channel
/// implementation on the test host.
abstract class ConnectivityProbe {
  /// A best-effort "is there any network right now" check. Implementations fail **open**
  /// (return `true` on error) — a false "offline" would hide the whole Alexa surface.
  Future<bool> isOnline();

  /// Emits `true`/`false` as the OS network state changes. Errors are swallowed.
  Stream<bool> onChange();
}

class _RealConnectivityProbe implements ConnectivityProbe {
  final Connectivity _connectivity = Connectivity();

  /// `connectivity_plus` has no method-channel implementation under `flutter test`, and merely
  /// listening to its event channel reports a `MissingPluginException` that fails the test. A
  /// `flutter test` run always sets this — production builds never do.
  static final bool _inFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');

  static bool _online(List<ConnectivityResult> results) =>
      results.isNotEmpty && !(results.length == 1 && results.first == ConnectivityResult.none);

  @override
  Future<bool> isOnline() async {
    if (_inFlutterTest) return true;
    try {
      return _online(await _connectivity.checkConnectivity());
    } catch (_) {
      return true;
    }
  }

  @override
  Stream<bool> onChange() => _inFlutterTest
      ? const Stream<bool>.empty()
      : _connectivity.onConnectivityChanged.map(_online).handleError((Object _) {});
}

/// Whether the device currently has a working network connection, as a single
/// [ValueNotifier] every view can listen to (mirrors `AlexaConnectionService.status`).
///
/// `connectivity_plus` reports *interface* availability, not whether the Food Manager server is
/// actually reachable — so on every offline→online transition this also fires [onBackOnline],
/// which `AppServices` wires to `AlexaConnectionService.maybeRefresh()`.
class ConnectivityService {
  ConnectivityService({ConnectivityProbe? probe, Future<void> Function()? onBackOnline})
      : _probe = probe ?? _RealConnectivityProbe(),
        _onBackOnline = onBackOnline {
    unawaited(_init());
  }

  final ConnectivityProbe _probe;
  final Future<void> Function()? _onBackOnline;

  /// `false` until the first probe says otherwise — the app assumes it is online.
  final ValueNotifier<bool> isOffline = ValueNotifier<bool>(false);

  StreamSubscription<bool>? _sub;

  Future<void> _init() async {
    try {
      isOffline.value = !(await _probe.isOnline());
    } catch (_) {
      isOffline.value = false; // fail open — a false "offline" would hide the Alexa surface
    }
    try {
      _sub = _probe.onChange().listen(
        (bool online) {
          final bool wasOffline = isOffline.value;
          isOffline.value = !online;
          if (wasOffline && online && _onBackOnline != null) {
            unawaited(_onBackOnline());
          }
        },
        onError: (Object _) {},
      );
    } catch (_) {
      /* no live updates — the startup probe value stands */
    }
  }

  void dispose() {
    unawaited(_sub?.cancel());
    isOffline.dispose();
  }
}
