import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/outbox_record.dart';
import 'error_reporting_service.dart' show ErrorReporter;
import 'events_client.dart';
import 'outbox_repository.dart';

/// Delivers the queued categorisation quality records (spec 033) and nothing else in the outbox.
/// Entirely in the background: no connection or a busy server keeps them for later, silently; a
/// refusal drops them.
class CategorisationTelemetrySender {
  CategorisationTelemetrySender({
    required OutboxRepository outbox,
    required EventsClient client,
    Future<bool> Function(String type)? allowed,
    ErrorReporter? onError,
    DateTime Function()? now,
  })  : _outbox = outbox,
        _client = client,
        _allowed = allowed,
        _onError = onError,
        _now = now ?? DateTime.now;

  /// Older than this the data says little about the current build, so it is let go.
  static const Duration maxAge = Duration(days: 7);

  static const String sharedNamesPath = '/categorisation/shared-names';

  final OutboxRepository _outbox;
  final EventsClient _client;

  /// Asked before each record is sent: consent can be withdrawn while records wait.
  final Future<bool> Function(String type)? _allowed;
  final ErrorReporter? _onError;
  final DateTime Function() _now;

  Future<void>? _running;
  bool _again = false;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;

  /// Sends now, on every app resume and every [interval].
  void startAutomaticFlushing({Duration interval = const Duration(minutes: 1)}) {
    dispose();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(flush()));
    _timer = Timer.periodic(interval, (_) => unawaited(flush()));
    unawaited(flush());
  }

  /// Sends a record just queued, once automatic flushing has started.
  void kick() {
    if (_timer != null) unawaited(flush());
  }

  void dispose() {
    _lifecycle?.dispose();
    _lifecycle = null;
    _timer?.cancel();
    _timer = null;
  }

  /// Never throws. A call made while one is running is covered by another pass of that run.
  Future<void> flush() {
    _again = true;
    return _running ??= _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    try {
      while (_again) {
        _again = false;
        if (!await _sendQueued()) return;
      }
    } catch (error, stack) {
      _onError?.call(error, stack, 'categorization.send');
    }
  }

  /// False when the server could not take a record, so the rest wait too.
  Future<bool> _sendQueued() async {
    for (final OutboxRecord record in await _outbox.list()) {
      final bool sharedName = record.type == OutboxRepository.sharedNameType;
      if (!sharedName && record.type != OutboxRepository.categorisationOutcomeType) continue;

      if (_now().toUtc().difference(record.capturedAt) > maxAge || !(await _allowed?.call(record.type) ?? true)) {
        await _outbox.ack(record.id);
        continue;
      }
      final DeliveryResult result = sharedName
          ? await _client.postJson(sharedNamesPath, record.payload)
          : await _client.sendWithResult(record.type, record.payload);
      if (result == DeliveryResult.retry) return false;
      await _outbox.ack(record.id);
    }
    return true;
  }
}
