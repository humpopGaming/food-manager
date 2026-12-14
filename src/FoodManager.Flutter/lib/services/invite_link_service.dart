import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:play_install_referrer/play_install_referrer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'error_reporting_service.dart' show ErrorReporter;

/// The website that hosts the join page and the Android App Links verification file
/// (`/.well-known/assetlinks.json`). Both live in the website's own repo.
const String kInviteLinkHost = 'foodmanager.online';

/// Invite codes are five digits (the server's `ToString("D5")`).
final RegExp _inviteCode = RegExp(r'^\d{5}$');

/// The link a shared invite carries. With the app installed, Android opens the app on the join
/// sheet (App Links); without it, the join page sends the person to the Play Store with the code
/// as the install referrer, and the first launch picks it up.
String inviteLinkFor(String code) => 'https://$kInviteLinkHost/join/$code';

/// The text shared through Text / WhatsApp. The code stays visible so it can still be typed in
/// by hand (Settings → Redeem invite code).
String inviteShareMessage(String code) =>
    'Join my Food Manager shopping list: ${inviteLinkFor(code)}\n'
    'Already have the app? You can also enter code $code in Settings.';

/// The code in a join link, or null for anything else.
String? inviteCodeFromUri(Uri uri) {
  if (uri.scheme != 'https') return null;
  if (uri.host != kInviteLinkHost && uri.host != 'www.$kInviteLinkHost') return null;
  final List<String> segments = uri.pathSegments.where((String s) => s.isNotEmpty).toList();
  if (segments.length != 2 || segments.first != 'join') return null;
  final String code = segments[1];
  return _inviteCode.hasMatch(code) ? code : null;
}

/// The code the join page put in the Play Store link (`referrer=invite%3D04217`), or null.
String? inviteCodeFromReferrer(String? referrer) {
  if (referrer == null || referrer.isEmpty) return null;
  final Map<String, String> params;
  try {
    params = Uri.splitQueryString(referrer);
  } catch (_) {
    return null;
  }
  final String? code = params['invite'];
  return code != null && _inviteCode.hasMatch(code) ? code : null;
}

/// Where links come from. The defaults call the platform plugins; tests pass fakes.
class InviteLinkSources {
  InviteLinkSources({
    required this.initialLink,
    required this.linkStream,
    required this.installReferrer,
    required this.referrerChecked,
    required this.markReferrerChecked,
  });

  factory InviteLinkSources.platform() {
    final AppLinks appLinks = AppLinks();
    return InviteLinkSources(
      initialLink: appLinks.getInitialLink,
      linkStream: () => appLinks.uriLinkStream,
      installReferrer: () async => (await PlayInstallReferrer.installReferrer).installReferrer,
      referrerChecked: () async =>
          (await SharedPreferences.getInstance()).getBool(_referrerCheckedKey) ?? false,
      markReferrerChecked: () async =>
          (await SharedPreferences.getInstance()).setBool(_referrerCheckedKey, true),
    );
  }

  static const String _referrerCheckedKey = 'invite_install_referrer_checked';

  final Future<Uri?> Function() initialLink;
  final Stream<Uri> Function() linkStream;
  final Future<String?> Function() installReferrer;
  final Future<bool> Function() referrerChecked;
  final Future<void> Function() markReferrerChecked;
}

/// Turns an invite link (or the Play install referrer, on the first launch after installing from
/// one) into a [pendingCode] for the UI to offer on the join sheet. It only reads; joining is still
/// the user's tap. Failures are quiet: a missing link only means the code is typed by hand.
class InviteLinkService {
  InviteLinkService({InviteLinkSources? sources, ErrorReporter? onError})
      : _sources = sources ?? InviteLinkSources.platform(),
        _onError = onError;

  final InviteLinkSources _sources;
  final ErrorReporter? _onError;
  StreamSubscription<Uri>? _subscription;
  bool _started = false;

  /// The code waiting to be offered on the join sheet, or null.
  final ValueNotifier<String?> pendingCode = ValueNotifier<String?>(null);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      _subscription = _sources.linkStream().listen(_offer, onError: _report);
      final Uri? initial = await _sources.initialLink();
      if (initial != null) _offer(initial);
    } catch (error, stack) {
      _report(error, stack);
    }
    if (pendingCode.value == null) await _checkInstallReferrerOnce();
  }

  /// Takes the pending code, so it is offered once.
  String? consume() {
    final String? code = pendingCode.value;
    pendingCode.value = null;
    return code;
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    pendingCode.dispose();
  }

  void _offer(Uri uri) {
    final String? code = inviteCodeFromUri(uri);
    if (code != null) pendingCode.value = code;
  }

  /// The referrer only means anything on the first launch after an install, so it is read once.
  Future<void> _checkInstallReferrerOnce() async {
    try {
      if (await _sources.referrerChecked()) return;
    } catch (error, stack) {
      _report(error, stack);
      return;
    }
    try {
      final String? code = inviteCodeFromReferrer(await _sources.installReferrer());
      if (code != null) pendingCode.value = code;
    } catch (_) {
      // No Play Store (emulator, sideload) or the referrer service is unavailable: nothing to
      // offer, and nothing the user needs to know about.
    }
    try {
      await _sources.markReferrerChecked();
    } catch (error, stack) {
      _report(error, stack);
    }
  }

  void _report(Object error, [StackTrace? stack]) {
    // A plugin missing (unit tests, unsupported platform) is not a fault.
    if (error is MissingPluginException) return;
    _onError?.call(error, stack ?? StackTrace.current, 'invite.link');
  }
}
