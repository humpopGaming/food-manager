import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

/// The custom URL scheme the app registers (AndroidManifest's `CallbackActivity`) to receive the
/// result of a Microsoft or Amazon sign-in run in the browser.
const String appAuthCallbackScheme = 'com.humpopgaming.foodmanager.auth';

/// A PKCE (RFC 7636) verifier/challenge pair. The challenge goes to the server when the browser
/// sign-in starts; only the app that holds the verifier can redeem the handoff that comes back, so
/// another app that registers the same URL scheme cannot use what it intercepts.
class Pkce {
  Pkce._(this.verifier, this.challenge);

  /// A fresh random verifier (256 bits, base64url, 43 characters).
  factory Pkce.generate([Random? random]) {
    final Random rng = random ?? Random.secure();
    final List<int> bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return Pkce.fromVerifier(base64Url.encode(bytes).replaceAll('=', ''));
  }

  factory Pkce.fromVerifier(String verifier) {
    final String challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    return Pkce._(verifier, challenge);
  }

  final String verifier;

  /// `base64url(sha256(verifier))`, no padding (method `S256`).
  final String challenge;
}

/// What the server's browser flow sends back to the app: a one-time [handoff], or an [error]
/// (`cancelled` when the user declined at the provider, `failed` otherwise).
class WebAuthCallback {
  const WebAuthCallback({this.handoff, this.error});

  final String? handoff;
  final String? error;

  factory WebAuthCallback.parse(String callbackUrl) {
    try {
      final Map<String, String> query = Uri.parse(callbackUrl).queryParameters;
      final String? handoff = query['handoff'];
      if (handoff != null && handoff.isNotEmpty) return WebAuthCallback(handoff: handoff);
      return WebAuthCallback(error: query['error'] ?? 'failed');
    } catch (_) {
      return const WebAuthCallback(error: 'failed');
    }
  }
}

/// The user closed the browser tab before finishing. Not an error.
class WebAuthCancelledException implements Exception {
  const WebAuthCancelledException();
  @override
  String toString() => 'WebAuthCancelledException';
}

/// Seam between the app and the browser-tab OAuth plugin, so tests never open a browser.
abstract class WebAuthClient {
  /// Opens [url] in a browser tab and returns the full callback URL it redirects to
  /// (a [callbackScheme] URL). Throws [WebAuthCancelledException] if the user backs out.
  Future<String> authenticate({required Uri url, required String callbackScheme});
}

typedef WebAuthenticate = Future<String> Function({required String url, required String callbackUrlScheme});

class RealWebAuthClient implements WebAuthClient {
  /// [authenticate] is the plugin call; overridable only so a test can exercise the mapping.
  RealWebAuthClient({WebAuthenticate? authenticate}) : _authenticate = authenticate ?? _plugin;

  final WebAuthenticate _authenticate;

  static Future<String> _plugin({required String url, required String callbackUrlScheme}) =>
      FlutterWebAuth2.authenticate(url: url, callbackUrlScheme: callbackUrlScheme);

  @override
  Future<String> authenticate({required Uri url, required String callbackScheme}) async {
    try {
      return await _authenticate(url: url.toString(), callbackUrlScheme: callbackScheme);
    } on PlatformException catch (e) {
      if (e.code == 'CANCELED') throw const WebAuthCancelledException();
      rethrow;
    }
  }
}
