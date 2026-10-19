import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'error_reporting_service.dart';
import 'recipe_directions_parser.dart';
import 'robots_txt.dart';

/// Why directions could not be shown.
enum DirectionsFailure {
  /// No connection, a timeout, or the site is having trouble. Worth trying again.
  unavailable,

  /// The site does not allow it (robots.txt, or it refused us). Not worth retrying; the user can
  /// still open the original page.
  blocked,

  /// The page is gone, is not a recipe page, or has no directions in it.
  notFound,
}

/// Either the directions or the reason there are none.
class DirectionsResult {
  const DirectionsResult.found(List<DirectionStep> this.steps) : failure = null;
  const DirectionsResult.failed(DirectionsFailure this.failure) : steps = null;

  final List<DirectionStep>? steps;
  final DirectionsFailure? failure;
}

/// Gets a recipe's directions from its source page, on demand, when the user asks to see them.
/// Never throws. Nothing it returns is stored: directions belong to the source site and are shown
/// (with the site's name and a link) only to the person who asked.
abstract class DirectionsFetcher {
  Future<DirectionsResult> fetch(Uri url);
}

/// Fetches from the phone itself, like a browser the user pointed at the page, so no recipe page
/// ever passes through our servers. It is a careful guest: it reads robots.txt first (for every
/// redirect hop too), identifies itself, never sends cookies, stays on https, follows only a few
/// redirects, caps the download, and gives up after [timeout].
class HttpDirectionsFetcher implements DirectionsFetcher {
  HttpDirectionsFetcher({
    this.userAgent = defaultUserAgent,
    this.timeout = const Duration(seconds: 15),
    this.maxBytes = 3 * 1024 * 1024,
    this.maxRedirects = 3,
    this.allowHttp = false,
    this.onError,
  });

  /// Names us honestly to the site. TODO before release: add a contact URL (RELEASE-CHECKLIST.md §7).
  static const String defaultUserAgent = 'FoodManagerApp/0.1 (Android; fetched at a user\'s request)';

  final String userAgent;
  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;

  /// Only tests (a local server) turn this on; production is https only.
  final bool allowHttp;
  final ErrorReporter? onError;

  /// robots.txt per site, for the life of this fetcher, so a second recipe from a site does not
  /// re-read it.
  final Map<String, RobotsTxt> _robots = <String, RobotsTxt>{};

  /// The product token robots.txt groups are matched against: "FoodManagerApp" from "FoodManagerApp/0.1 (...)".
  String get _agentToken => userAgent.split(RegExp(r'[/ ]')).first;

  bool _schemeOk(Uri url) => url.scheme == 'https' || (allowHttp && url.scheme == 'http');

  @override
  Future<DirectionsResult> fetch(Uri url) async {
    final HttpClient client = HttpClient()
      ..userAgent = userAgent
      ..connectionTimeout = timeout
      ..autoUncompress = true;
    try {
      Uri current = url;
      for (int hop = 0; hop <= maxRedirects; hop++) {
        if (!_schemeOk(current) || current.host.isEmpty) {
          return const DirectionsResult.failed(DirectionsFailure.blocked);
        }
        final DirectionsFailure? robotsProblem = await _checkRobots(client, current);
        if (robotsProblem != null) return DirectionsResult.failed(robotsProblem);

        final HttpClientRequest request = await client.getUrl(current).timeout(timeout);
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml');
        final HttpClientResponse response = await request.close().timeout(timeout);

        if (response.isRedirect) {
          final String? location = response.headers.value(HttpHeaders.locationHeader);
          await response.drain<void>();
          final Uri? next = location == null ? null : current.resolve(location);
          if (next == null) return const DirectionsResult.failed(DirectionsFailure.notFound);
          current = next;
          continue;
        }
        return await _read(response).timeout(timeout);
      }
      return const DirectionsResult.failed(DirectionsFailure.notFound); // too many redirects
    } on TimeoutException {
      return const DirectionsResult.failed(DirectionsFailure.unavailable);
    } on SocketException {
      return const DirectionsResult.failed(DirectionsFailure.unavailable);
    } on HandshakeException {
      return const DirectionsResult.failed(DirectionsFailure.unavailable);
    } on HttpException {
      return const DirectionsResult.failed(DirectionsFailure.unavailable);
    } catch (error, stack) {
      onError?.call(error, stack, 'recipes.directions');
      return const DirectionsResult.failed(DirectionsFailure.unavailable);
    } finally {
      client.close(force: true);
    }
  }

  Future<DirectionsResult> _read(HttpClientResponse response) async {
    final int status = response.statusCode;
    if (status == 404 || status == 410) {
      await response.drain<void>();
      return const DirectionsResult.failed(DirectionsFailure.notFound);
    }
    if (status == 429 || status >= 500) {
      await response.drain<void>();
      return const DirectionsResult.failed(DirectionsFailure.unavailable);
    }
    if (status < 200 || status >= 300) {
      await response.drain<void>();
      return const DirectionsResult.failed(DirectionsFailure.blocked);
    }
    final String type = (response.headers.contentType?.mimeType ?? '').toLowerCase();
    if (!type.contains('html')) {
      await response.drain<void>();
      return const DirectionsResult.failed(DirectionsFailure.notFound);
    }
    final BytesBuilder bytes = BytesBuilder(copy: false);
    await for (final List<int> chunk in response) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) return const DirectionsResult.failed(DirectionsFailure.notFound);
    }
    final List<DirectionStep>? steps = extractDirections(utf8.decode(bytes.takeBytes(), allowMalformed: true));
    return steps == null ? const DirectionsResult.failed(DirectionsFailure.notFound) : DirectionsResult.found(steps);
  }

  /// Null when [url] may be fetched; otherwise why not. A missing robots.txt (4xx) allows
  /// everything; one that errors (5xx) or cannot be reached means we do not fetch (RFC 9309).
  Future<DirectionsFailure?> _checkRobots(HttpClient client, Uri url) async {
    final String origin = '${url.scheme}://${url.authority}';
    RobotsTxt? rules = _robots[origin];
    if (rules == null) {
      final HttpClientRequest request = await client.getUrl(Uri.parse('$origin/robots.txt')).timeout(timeout);
      request.followRedirects = true;
      request.headers.set(HttpHeaders.acceptHeader, 'text/plain');
      final HttpClientResponse response = await request.close().timeout(timeout);
      final int status = response.statusCode;
      if (status >= 200 && status < 300) {
        final BytesBuilder bytes = BytesBuilder(copy: false);
        await for (final List<int> chunk in response) {
          bytes.add(chunk);
          if (bytes.length > 512 * 1024) break;
        }
        rules = RobotsTxt.parse(utf8.decode(bytes.takeBytes(), allowMalformed: true));
      } else if (status >= 400 && status < 500) {
        await response.drain<void>();
        rules = RobotsTxt.allowAll;
      } else {
        await response.drain<void>();
        return DirectionsFailure.unavailable;
      }
      _robots[origin] = rules;
    }
    final String path = url.path.isEmpty ? '/' : url.path;
    return rules.allows(_agentToken, url.hasQuery ? '$path?${url.query}' : path) ? null : DirectionsFailure.blocked;
  }
}

/// A scripted [DirectionsFetcher] for tests and previews.
class FakeDirectionsFetcher implements DirectionsFetcher {
  FakeDirectionsFetcher({this.result, this.delay = Duration.zero});

  /// What the next fetches return. Null means a generic recipe's worth of steps.
  DirectionsResult? result;
  Duration delay;

  /// How many times [fetch] has been called, and with what.
  final List<Uri> calls = <Uri>[];

  @override
  Future<DirectionsResult> fetch(Uri url) async {
    calls.add(url);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return result ??
        const DirectionsResult.found(<DirectionStep>[
          DirectionStep('Heat the oven.'),
          DirectionStep('Mix everything together.'),
          DirectionStep('Bake until golden.'),
        ]);
  }
}
