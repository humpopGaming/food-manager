import 'dart:convert';
import 'dart:io';

/// Delivers a single `{type, payload}` record to the server's generic
/// `POST /events` endpoint. Uses `dart:io`'s `HttpClient` directly — a
/// single POST call doesn't justify adding the `http` package.
class EventsClient {
  EventsClient({required this.baseUrl});

  final String baseUrl;

  /// Sends [type]/[payload] to the events endpoint. Returns `true` only if
  /// the server confirmed receipt (a 2xx response) — any non-2xx response,
  /// network failure, or timeout is treated as "not delivered" so the
  /// caller leaves the record queued for a later retry.
  Future<bool> send(String type, Map<String, dynamic> payload) async {
    final HttpClient httpClient = HttpClient();
    try {
      final HttpClientRequest request = await httpClient
          .postUrl(Uri.parse('$baseUrl/events'))
          .timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(<String, dynamic>{'type': type, 'payload': payload}));

      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 10));
      await response.drain<void>();

      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      httpClient.close(force: true);
    }
  }
}
