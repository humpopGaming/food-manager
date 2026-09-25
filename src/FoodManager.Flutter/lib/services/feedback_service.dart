import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Launches [uri] in whatever app handles it; resolves false when nothing can.
typedef LaunchUri = Future<bool> Function(Uri uri);

/// The four diagnostic facts a feedback e-mail carries — deliberately nothing else: no list
/// content, account e-mail or identifiers (spec 020, US1).
class FeedbackContext {
  const FeedbackContext({
    required this.appVersion,
    required this.buildNumber,
    required this.deviceModel,
    required this.osVersion,
  });

  const FeedbackContext.unknown()
      : appVersion = 'unknown',
        buildNumber = 'unknown',
        deviceModel = 'unknown',
        osVersion = 'unknown';

  final String appVersion;
  final String buildNumber;
  final String deviceModel;
  final String osVersion;
}

/// "Send feedback" (spec 020, US1): opens the tester's mail app with a pre-filled message to the
/// maintainer. A `mailto:` launch is local — no network call, so it works offline (the mail app
/// queues the message itself). Every failure resolves to `false` so the page can show a helpful
/// message instead of a silent no-op or a crash.
class FeedbackService {
  FeedbackService({LaunchUri? launch, Future<FeedbackContext> Function()? loadContext})
      : _launch = launch ?? _defaultLaunch,
        _loadContext = loadContext ?? _defaultLoadContext;

  static const String recipient = 'humpop.gaming@gmail.com';
  static const String subject = 'Food Manager feedback';

  final LaunchUri _launch;
  final Future<FeedbackContext> Function() _loadContext;

  /// `+` for a space is only valid in form encoding; several mail apps show it literally in a
  /// `mailto:` subject/body, so the query is built by hand with `%20`.
  Uri buildUri(FeedbackContext context) {
    final String body = '\n\n'
        'App version: ${context.appVersion} (${context.buildNumber})\n'
        'Device: ${context.deviceModel}\n'
        'Android: ${context.osVersion}\n'
        'Feedback: (write above this block)\n';
    final String query = 'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}';
    return Uri(scheme: 'mailto', path: recipient, query: query);
  }

  /// Returns true when a mail app was opened.
  Future<bool> send() async {
    FeedbackContext context;
    try {
      context = await _loadContext();
    } catch (_) {
      // Diagnostics are a nicety — never block feedback on them.
      context = const FeedbackContext.unknown();
    }
    try {
      return await _launch(buildUri(context));
    } catch (error) {
      debugPrint('[Feedback] launch failed: $error');
      return false;
    }
  }

  static Future<bool> _defaultLaunch(Uri uri) => launchUrl(uri);

  static Future<FeedbackContext> _defaultLoadContext() async {
    final PackageInfo info = await PackageInfo.fromPlatform();
    String model = 'unknown';
    String os = Platform.operatingSystemVersion;
    try {
      final AndroidDeviceInfo android = await DeviceInfoPlugin().androidInfo;
      model = '${android.manufacturer} ${android.model}';
      os = 'Android ${android.version.release}';
    } catch (_) {
      // best effort
    }
    return FeedbackContext(
      appVersion: info.version,
      buildNumber: info.buildNumber,
      deviceModel: model,
      osVersion: os,
    );
  }
}
