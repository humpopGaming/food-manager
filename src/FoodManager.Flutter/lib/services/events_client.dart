import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;

/// The host used to reach the local dev API from the Android emulator (see
/// `api_config.dart`). Only this exact host gets the debug cert bypass below.
const String _devHost = '10.0.2.2';

/// What became of a record: [delivered] and [rejected] are both final; [retry] keeps it queued.
enum DeliveryResult { delivered, rejected, retry }

/// Delivers a single `{type, payload}` record to the server's generic
/// `POST /events` endpoint. Uses `dart:io`'s `HttpClient` directly — a
/// single POST call doesn't justify adding the `http` package.
class EventsClient {
  EventsClient({required this.baseUrl, HttpClient Function()? httpClientFactory})
      : _httpClientFactory = httpClientFactory ?? HttpClient.new;

  final String baseUrl;
  final HttpClient Function() _httpClientFactory;

  /// Sends [type]/[payload] to the events endpoint. Returns `true` only if
  /// the server confirmed receipt (a 2xx response) — any non-2xx response,
  /// network failure, or timeout is treated as "not delivered" so the
  /// caller leaves the record queued for a later retry.
  Future<bool> send(String type, Map<String, dynamic> payload) async =>
      await sendWithResult(type, payload) == DeliveryResult.delivered;

  /// [send], saying whether a refused record is worth sending again (spec 033).
  Future<DeliveryResult> sendWithResult(String type, Map<String, dynamic> payload) =>
      postJson('/events', <String, dynamic>{'type': type, 'payload': payload});

  /// POSTs [body] as JSON to [path]. Never throws.
  Future<DeliveryResult> postJson(String path, Map<String, dynamic> body) async {
    HttpClient? httpClient;
    try {
      httpClient = _httpClientFactory();
      // The API's https cert is the local ASP.NET Core dev certificate, which
      // the emulator doesn't trust. Skip verification only in debug builds and
      // only for the known dev host — never in release, never for any other host.
      if (kDebugMode) {
        httpClient.badCertificateCallback = (X509Certificate cert, String host, int port) => host == _devHost;
      }
      final HttpClientRequest request =
          await httpClient.postUrl(Uri.parse('$baseUrl$path')).timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));

      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      final String reply = await utf8.decoder.bind(response).join().timeout(const Duration(seconds: 10));
      return _resultFor(response.statusCode, reply);
    } catch (_) {
      return DeliveryResult.retry;
    } finally {
      httpClient?.close(force: true);
    }
  }

  static DeliveryResult _resultFor(int status, String reply) {
    if (status >= 200 && status < 300) return DeliveryResult.delivered;
    if (const <int>{400, 404, 409, 413, 422}.contains(status)) return DeliveryResult.rejected;
    // The per-sender daily cap is final; API Gateway throttling is not.
    if (status == 429 && reply.contains('sender_daily_cap')) return DeliveryResult.rejected;
    return DeliveryResult.retry;
  }
}
