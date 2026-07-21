import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:package_info_plus/package_info_plus.dart';

import '../models/outbox_record.dart';
import 'events_client.dart';
import 'outbox_repository.dart';

/// Captures unhandled on-device errors into [OutboxRepository] and flushes
/// the queue to the server's events endpoint via [EventsClient] whenever
/// triggered (app resume/foreground, a periodic timer while active, or a
/// best-effort immediate attempt right after capture). Enqueueing on capture
/// always succeeds independent of the network; a flush attempt failing just
/// leaves the record queued for the next trigger.
class ErrorReportingService {
  ErrorReportingService({
    required OutboxRepository outboxRepository,
    required EventsClient eventsClient,
  })  : _outboxRepository = outboxRepository,
        _eventsClient = eventsClient;

  final OutboxRepository _outboxRepository;
  final EventsClient _eventsClient;
  AppLifecycleListener? _lifecycleListener;
  Timer? _flushTimer;

  /// Starts the background flush triggers: on app resume/foreground, and on
  /// a periodic timer while the app is active. No OS connectivity watcher is
  /// used — a failed send just leaves records queued for the next trigger
  /// (see research.md §2, §4).
  void startAutomaticFlushing({Duration interval = const Duration(minutes: 5)}) {
    _lifecycleListener = AppLifecycleListener(onResume: () => unawaited(flush()));
    _flushTimer = Timer.periodic(interval, (_) => unawaited(flush()));
  }

  void dispose() {
    _lifecycleListener?.dispose();
    _flushTimer?.cancel();
  }

  /// Wires Flutter's global error hooks to [captureError]. Call once during
  /// app startup.
  void registerGlobalHandlers() {
    final FlutterExceptionHandler? previousOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      unawaited(captureError(details.exception, details.stack, screen: 'flutter'));
      previousOnError?.call(details);
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      unawaited(captureError(error, stack, screen: 'platform'));
      return true;
    };
  }

  Future<void> captureError(Object error, StackTrace? stackTrace, {String? screen}) async {
    final Map<String, dynamic> payload = <String, dynamic>{
      'message': error.toString(),
      'stackTrace': stackTrace?.toString() ?? '',
      if (screen != null) 'screen': screen,
      'device': await _deviceDetails(),
    };
    await _outboxRepository.enqueue('client-error', payload);
    // Best-effort immediate delivery attempt — capture above already
    // succeeded and doesn't depend on this; a failure here just leaves the
    // record queued for the next lifecycle/timer-triggered flush.
    unawaited(flush());
  }

  /// Sends every queued record to the server in queue order, removing only
  /// the ones the server confirms it received (FR-010, FR-011).
  Future<void> flush() async {
    final List<OutboxRecord> records = await _outboxRepository.list();
    for (final OutboxRecord record in records) {
      final bool delivered = await _eventsClient.send(record.type, record.payload);
      if (delivered) {
        await _outboxRepository.ack(record.id);
      }
    }
  }

  Future<Map<String, dynamic>> _deviceDetails() async {
    final PackageInfo packageInfo = await PackageInfo.fromPlatform();
    String model = 'unknown';
    String osVersion = Platform.operatingSystemVersion;
    try {
      final AndroidDeviceInfo android = await DeviceInfoPlugin().androidInfo;
      model = '${android.manufacturer} ${android.model}';
      osVersion = 'Android ${android.version.release}';
    } catch (_) {
      // Device info is best-effort diagnostic detail — never block capture on it.
    }
    return <String, dynamic>{
      'model': model,
      'osVersion': osVersion,
      'appVersion': '${packageInfo.version}+${packageInfo.buildNumber}',
    };
  }
}
