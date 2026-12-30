import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:in_app_update/in_app_update.dart';

import 'error_reporting_service.dart';

/// What Google Play says about a newer version of this app.
@immutable
class AppUpdateCheck {
  const AppUpdateCheck({required this.available, required this.flexibleAllowed, required this.downloaded});

  /// Play has a newer build than the one running.
  final bool available;

  /// Play lets this update download in the background while the app is in use.
  final bool flexibleAllowed;

  /// A background download from an earlier run has finished and is waiting to be installed.
  final bool downloaded;
}

enum AppUpdateDownloadState { downloading, downloaded, failed }

/// This install cannot use Play's in-app updates: it was not installed from Play, Play is missing,
/// or the device will not allow it right now (e.g. low storage). Expected, never reported.
class AppUpdateUnavailableException implements Exception {
  const AppUpdateUnavailableException(this.reason);
  final String reason;

  @override
  String toString() => 'AppUpdateUnavailableException($reason)';
}

/// Seam over Play's in-app update API, so the service and the tests never touch the plugin.
/// [PlayAppUpdatePlatform] is the real thing.
abstract class AppUpdatePlatform {
  Future<AppUpdateCheck> check();

  /// Asks Play to start the background download. Play shows its own small "Update?" prompt; returns
  /// false if the user said no.
  Future<bool> startDownload();

  Stream<AppUpdateDownloadState> downloadStates();

  /// Installs the downloaded update. Play closes and restarts the app.
  Future<void> install();
}

/// Never finds an update and never touches Play. Debug builds and `flutter test` use it.
class NoAppUpdatePlatform implements AppUpdatePlatform {
  const NoAppUpdatePlatform();

  @override
  Future<AppUpdateCheck> check() async =>
      const AppUpdateCheck(available: false, flexibleAllowed: false, downloaded: false);

  @override
  Future<bool> startDownload() async => false;

  @override
  Stream<AppUpdateDownloadState> downloadStates() => const Stream<AppUpdateDownloadState>.empty();

  @override
  Future<void> install() async {}
}

class PlayAppUpdatePlatform implements AppUpdatePlatform {
  const PlayAppUpdatePlatform();

  /// Play Core install error codes that mean "this install can't use in-app updates", not a fault:
  /// API not available (-3), install not allowed now (-6), Play Store missing (-9), app not owned,
  /// i.e. not installed from Play (-10). A Play Store that cannot be bound (updating, disabled or
  /// killed) gives no code, only the message (#165).
  static final RegExp _unavailable = RegExp(r'\((-3|-6|-9|-10)\)|Failed to bind to the service');

  static Never _rethrow(PlatformException error, StackTrace stack) {
    if (_unavailable.hasMatch(error.message ?? '')) {
      throw AppUpdateUnavailableException(error.message ?? error.code);
    }
    Error.throwWithStackTrace(error, stack);
  }

  @override
  Future<AppUpdateCheck> check() async {
    try {
      // Play answers from its own cache, but a slow connection must never leave this hanging.
      final AppUpdateInfo info = await InAppUpdate.checkForUpdate().timeout(const Duration(seconds: 15));
      return AppUpdateCheck(
        available: info.updateAvailability == UpdateAvailability.updateAvailable,
        flexibleAllowed: info.flexibleUpdateAllowed,
        downloaded: info.installStatus == InstallStatus.downloaded,
      );
    } on PlatformException catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<bool> startDownload() async {
    try {
      return await InAppUpdate.startFlexibleUpdate() == AppUpdateResult.success;
    } on PlatformException catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Stream<AppUpdateDownloadState> downloadStates() => InAppUpdate.installUpdateListener
      .map((InstallStatus status) => switch (status) {
            InstallStatus.downloaded => AppUpdateDownloadState.downloaded,
            InstallStatus.failed || InstallStatus.canceled => AppUpdateDownloadState.failed,
            _ => AppUpdateDownloadState.downloading,
          })
      .handleError((Object _) {});

  @override
  Future<void> install() => InAppUpdate.completeFlexibleUpdate();
}

/// Play's in-app updates only work in a build installed from Play, so debug builds and tests never
/// call the plugin (same split as `defaultAdsPlatform`).
AppUpdatePlatform defaultAppUpdatePlatform({bool releaseMode = kReleaseMode}) =>
    releaseMode ? const PlayAppUpdatePlatform() : const NoAppUpdatePlatform();

/// Keeps the installed app up to date without a trip to the Play Store: when the app opens or comes
/// back to the front it asks Play for a newer build, downloads it in the background, then sets
/// [readyToInstall] so the app can offer "Restart". Nothing here can block or break the app: being
/// offline, a sideloaded build or a refused update all simply leave things as they are.
class AppUpdateService {
  AppUpdateService({AppUpdatePlatform? platform, ErrorReporter? onError})
      : _platform = platform ?? defaultAppUpdatePlatform(),
        _onError = onError;

  final AppUpdatePlatform _platform;
  final ErrorReporter? _onError;

  /// True while a downloaded update is waiting for the user to restart.
  final ValueNotifier<bool> readyToInstall = ValueNotifier<bool>(false);

  Future<void>? _checking;
  bool _downloading = false;

  /// The user said no to Play's prompt; not asked again until the app is next started.
  bool _declined = false;
  StreamSubscription<AppUpdateDownloadState>? _states;

  /// Safe to call on every start and resume: overlapping calls share one check.
  Future<void> checkForUpdate() => _checking ??= _check().whenComplete(() => _checking = null);

  Future<void> _check() async {
    if (_downloading) return;
    final AppUpdateCheck result;
    try {
      result = await _platform.check();
    } catch (error, stack) {
      _reportUnexpected(error, stack, 'appUpdate.check');
      return;
    }
    if (result.downloaded) {
      readyToInstall.value = true;
      return;
    }
    if (!result.available || !result.flexibleAllowed || _declined) return;

    _downloading = true;
    _states ??= _platform.downloadStates().listen(_onDownloadState, onError: (Object _) {});
    try {
      if (!await _platform.startDownload()) {
        _declined = true;
        _downloading = false;
      }
    } catch (error, stack) {
      _downloading = false;
      _reportUnexpected(error, stack, 'appUpdate.download');
    }
  }

  void _onDownloadState(AppUpdateDownloadState state) {
    switch (state) {
      case AppUpdateDownloadState.downloading:
        _downloading = true;
      case AppUpdateDownloadState.downloaded:
        _downloading = false;
        readyToInstall.value = true;
      case AppUpdateDownloadState.failed:
        // Usually the connection dropped; the next start or resume tries again.
        _downloading = false;
    }
  }

  /// "Restart": Play installs the update and relaunches the app.
  Future<void> installNow() async {
    readyToInstall.value = false;
    try {
      await _platform.install();
    } catch (error, stack) {
      _reportUnexpected(error, stack, 'appUpdate.install');
    }
  }

  /// "Later": hides the bar. The update stays downloaded and the next check offers it again.
  void later() => readyToInstall.value = false;

  void _reportUnexpected(Object error, StackTrace stack, String area) {
    if (error is AppUpdateUnavailableException || error is SocketException || error is TimeoutException) return;
    _onError?.call(error, stack, area);
  }

  void dispose() {
    unawaited(_states?.cancel());
    readyToInstall.dispose();
  }
}
