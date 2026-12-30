import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;

import 'transient_retry.dart';

/// The server answered a recipe request with a non-2xx status. The body is left out: it can echo
/// what the user typed.
class RecipeApiException implements Exception {
  const RecipeApiException(this.statusCode);

  final int statusCode;

  bool get isServerFault => statusCode >= 500;

  @override
  String toString() => 'RecipeApiException($statusCode)';
}

/// The one place the recipe endpoints are called over HTTP (`dart:io`, like `AuthApi`). A missing
/// connection, a refused or dropped connection and a timeout surface as the exceptions they are, so
/// callers and pages treat them as "offline" (`isConnectivityFailure`) and never report them.
class RecipeApiClient {
  RecipeApiClient({
    required this.baseUrl,
    this.timeout = const Duration(seconds: 15),
    this.retryDelays = kThrottleRetryDelays,
  });

  final String baseUrl;
  final Duration timeout;

  /// Waits before each retry of a throttled/unavailable answer (see [retryTransient]); empty disables retrying.
  final List<Duration> retryDelays;

  /// Calls [method] [path] and returns the decoded JSON body (null for an empty body). [bearer] is
  /// the app session token for the account endpoints. Throws [RecipeApiException] on a non-2xx.
  ///
  /// A 429/503 (and a 502/504 on GET) is retried after a short, jittered wait before it is reported,
  /// so a momentary backend throttle is invisible to the user.
  Future<Object?> send(String method, String path, {Object? body, String? bearer}) {
    return retryTransient<Object?>(
      () => _sendOnce(method, path, body: body, bearer: bearer),
      isTransient: (Object e) => e is RecipeApiException && isRetryableStatus(e.statusCode, method),
      delays: retryDelays,
    );
  }

  Future<Object?> _sendOnce(String method, String path, {Object? body, String? bearer}) async {
    final HttpClient client = HttpClient()..connectionTimeout = timeout;
    if (kDebugMode) {
      // The local dev API presents the ASP.NET dev certificate, which the emulator does not trust.
      // Only that exact host, only in debug builds (same rule as `EventsClient`).
      client.badCertificateCallback = (X509Certificate cert, String host, int port) => host == '10.0.2.2';
    }
    try {
      final HttpClientRequest request = await client.openUrl(method, Uri.parse('$baseUrl$path')).timeout(timeout);
      if (bearer != null) request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final HttpClientResponse response = await request.close().timeout(timeout);
      final String text = await utf8.decoder.bind(response).join().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) throw RecipeApiException(response.statusCode);
      return text.isEmpty ? null : jsonDecode(text);
    } finally {
      client.close(force: true);
    }
  }
}
