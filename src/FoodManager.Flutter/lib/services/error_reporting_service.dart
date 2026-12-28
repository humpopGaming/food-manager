import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:package_info_plus/package_info_plus.dart';

import '../models/outbox_record.dart';
import 'events_client.dart';
import 'outbox_repository.dart';

/// Reports an error the app caught and handled (so it can't reach the global hooks). Fire and
/// forget; implementations must never throw. See [ErrorReportingService.report].
typedef ErrorReporter = void Function(Object error, StackTrace? stackTrace, String context);

/// Captures on-device errors into [OutboxRepository] and flushes
/// the queue to the server's events endpoint via [EventsClient] whenever
/// triggered (app resume/foreground, a periodic timer while active, or a
/// best-effort immediate attempt right after capture). Enqueueing on capture
/// always succeeds independent of the network; a flush attempt failing just
/// leaves the record queued for the next trigger.
class ErrorReportingService {
  ErrorReportingService({
    required OutboxRepository outboxRepository,
    required EventsClient eventsClient,
    Future<bool> Function()? isEnabled,
    DateTime Function()? now,
  })  : _outboxRepository = outboxRepository,
        _eventsClient = eventsClient,
        _isEnabled = isEnabled ?? (() async => true),
        _now = now ?? DateTime.now;

  /// The only outbox record type this service owns. The outbox is shared with household sync,
  /// whose records must never be sent to `/events` (or acked away) from here.
  static const String recordType = 'client-error';

  /// A record still undelivered after this long is discarded, so one that can never be accepted
  /// can't sit at the head of the queue forever.
  static const Duration maxRecordAge = Duration(days: 7);

  static const int _maxMessageLength = 1000;
  static const int _maxStackLength = 8000;
  static const int _maxContextLength = 100;
  static const int _maxCapturesPerSession = 50;
  static const Duration _dedupeWindow = Duration(minutes: 1);

  final OutboxRepository _outboxRepository;
  final EventsClient _eventsClient;
  final Future<bool> Function() _isEnabled;
  final DateTime Function() _now;
  AppLifecycleListener? _lifecycleListener;
  Timer? _flushTimer;
  RawReceivePort? _isolateErrorPort;
  Future<void>? _inFlightFlush;
  int _capturedThisSession = 0;
  final Map<String, DateTime> _recentSignatures = <String, DateTime>{};

  /// Starts the background flush triggers: on app resume/foreground, and on
  /// a periodic timer while the app is active. No OS connectivity watcher is
  /// used — a failed send just leaves records queued for the next trigger
  /// (see research.md §2, §4).
  void startAutomaticFlushing({Duration interval = const Duration(minutes: 5)}) {
    _lifecycleListener = AppLifecycleListener(onResume: () => unawaited(flush()));
    _flushTimer = Timer.periodic(interval, (_) => unawaited(flush()));
    // Deliver anything left queued from a previous session (e.g. a crash) right away.
    unawaited(flush());
  }

  void dispose() {
    _lifecycleListener?.dispose();
    _flushTimer?.cancel();
    _isolateErrorPort?.close();
  }

  /// Fire-and-forget report of an error the app *handled* (caught and recovered from or degraded
  /// on). Unhandled errors reach [captureError] via the global hooks; this is for the catch blocks
  /// that would otherwise swallow the cause. Never throws.
  void report(Object error, StackTrace? stackTrace, String context) {
    if (isExpectedConnectivityFailure(error)) return;
    unawaited(captureError(error, stackTrace, handled: true, context: context));
  }

  /// Being offline or on a slow connection is normal for this app, not a bug — those failures are
  /// handled with UI/retry, and reporting them would drown out real errors.
  /// `dart:io` throws [HttpException] when a connection drops part-way through a response (#144);
  /// HTTP status codes arrive as the app's own `*RequestException` types, which are still reported.
  @visibleForTesting
  static bool isExpectedConnectivityFailure(Object error) =>
      error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is HttpException;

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

    // Errors thrown in other isolates (e.g. the ONNX embedder worker) never reach the hooks above.
    _isolateErrorPort?.close();
    _isolateErrorPort = RawReceivePort((dynamic pair) {
      final List<dynamic> errorAndStack = pair as List<dynamic>;
      unawaited(captureError(
        errorAndStack.first as Object,
        StackTrace.fromString(errorAndStack.last.toString()),
        screen: 'isolate',
      ));
    });
    Isolate.current.addErrorListener(_isolateErrorPort!.sendPort);
  }

  /// Records [error] in the outbox and tries to deliver it. Never throws — it runs inside error
  /// handlers, where a second failure would be lost or recurse. Does nothing while the user's
  /// diagnostics consent is off.
  Future<void> captureError(
    Object error,
    StackTrace? stackTrace, {
    String? screen,
    bool handled = false,
    String? context,
  }) async {
    try {
      if (!await _isEnabled()) return;
      if (_capturedThisSession >= _maxCapturesPerSession) return;

      // A FormatException's text quotes the source it failed to parse (a corrupt lists.json holds
      // Item names), so only its own message is sent.
      final String text = error is FormatException ? 'FormatException: ${error.message}' : error.toString();
      final String message = sanitize(text, _maxMessageLength);
      final String signature = '${context ?? screen}|${message.length > 200 ? message.substring(0, 200) : message}';
      final DateTime now = _now();
      final DateTime? last = _recentSignatures[signature];
      if (last != null && now.difference(last) < _dedupeWindow) return;
      _recentSignatures[signature] = now;
      _capturedThisSession++;

      final Map<String, dynamic> payload = <String, dynamic>{
        'message': message,
        'errorType': error.runtimeType.toString(),
        'stackTrace': sanitize(stackTrace?.toString() ?? '', _maxStackLength),
        'handled': handled,
        if (screen != null) 'screen': screen,
        if (context != null) 'context': sanitize(context, _maxContextLength),
        'device': await _deviceDetails(),
      };
      await _outboxRepository.enqueue(recordType, payload);
      // Best-effort immediate delivery attempt — capture above already
      // succeeded and doesn't depend on this; a failure here just leaves the
      // record queued for the next lifecycle/timer-triggered flush.
      unawaited(flush());
    } catch (_) {
      // Reporting is best-effort diagnostics; it must never surface a failure of its own.
    }
  }

  /// Strips content that could identify a person or grant access (emails, bearer/JWT tokens, URL
  /// query strings, long opaque tokens) and truncates to [maxLength]. Exception text can echo
  /// user input or request URLs, so nothing is sent verbatim.
  @visibleForTesting
  static String sanitize(String input, int maxLength) {
    String out = input
        .replaceAll(RegExp(r'eyJ[\w-]+\.[\w-]+\.[\w-]+'), '[token]')
        .replaceAll(RegExp(r'Bearer\s+\S+', caseSensitive: false), 'Bearer [token]')
        .replaceAll(RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+'), '[email]')
        .replaceAllMapped(RegExp(r'(https?://[^\s?#]+)\?[^\s]*'), (Match m) => '${m[1]}?[query]')
        .replaceAll(RegExp(r'[A-Za-z0-9_\-]{32,}'), '[opaque]');
    if (out.length > maxLength) out = out.substring(0, maxLength);
    return out;
  }

  /// Sends every queued error record to the server in queue order, removing only the ones the
  /// server confirms it received (FR-010, FR-011). Concurrent triggers (resume, timer, capture)
  /// share one run rather than sending the same record twice, and a run stops at the first
  /// failure — offline, that is one timeout, not one per queued record.
  Future<void> flush() => _inFlightFlush ??= _flushOnce().whenComplete(() => _inFlightFlush = null);

  Future<void> _flushOnce() async {
    try {
      final List<OutboxRecord> records = await _outboxRepository.list();
      for (final OutboxRecord record in records) {
        if (record.type != recordType) continue;
        if (_now().toUtc().difference(record.capturedAt) > maxRecordAge) {
          await _outboxRepository.ack(record.id);
          continue;
        }
        final bool delivered = await _eventsClient.send(record.type, record.payload);
        if (!delivered) return;
        await _outboxRepository.ack(record.id);
      }
    } catch (_) {
      // Outbox unreadable or similar — leave everything queued for the next trigger.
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
