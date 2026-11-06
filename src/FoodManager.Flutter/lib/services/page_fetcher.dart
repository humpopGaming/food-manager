import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'error_reporting_service.dart';
import 'robots_txt.dart';

/// Why a page could not be read.
enum PageFailure {
  /// No connection, a timeout, or the site is having trouble. Worth trying again.
  unavailable,

  /// The site does not allow it (robots.txt, or it refused us). Not worth retrying; the user can
  /// still open the original page.
  blocked,

  /// The page is gone, is not an HTML page, or is too big.
  notFound,
}

/// Either a page's HTML or the reason there is none.
class PageResult {
  const PageResult.ok(String this.html) : failure = null;
  const PageResult.failed(PageFailure this.failure) : html = null;

  final String? html;
  final PageFailure? failure;
}

/// Reads one web page the user pointed us at. Never throws.
abstract class PageFetcher {
  Future<PageResult> fetch(Uri url);
}

/// Fetches from the phone itself, like a browser the user pointed at the page, so no recipe page
/// ever passes through our servers. It is a careful guest: it reads robots.txt first (for every
/// redirect hop too), identifies itself, never sends cookies, stays on https, follows only a few
/// redirects, caps the download, and gives up after [timeout].
class HttpPageFetcher implements PageFetcher {
  HttpPageFetcher({
    this.userAgent = defaultUserAgent,
    this.timeout = const Duration(seconds: 15),
    this.maxBytes = 3 * 1024 * 1024,
    this.maxRedirects = 3,
    this.allowHttp = false,
    this.errorArea = 'recipes.page',
    this.onError,
  });

  /// Names us honestly to the site and gives it a URL to find out who we are and to contact us. The
  /// first token ("FoodManagerApp") is what robots.txt groups are matched against.
  static const String defaultUserAgent =
      'FoodManagerApp/0.1 (Android; fetched at a user\'s request; +https://foodmanager.online)';

  final String userAgent;
  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;

  /// Only tests (a local server) turn this on; production is https only.
  final bool allowHttp;

  /// The `area` an unexpected error is reported under.
  final String errorArea;
  final ErrorReporter? onError;

  /// robots.txt per site, for the life of this fetcher, so a second recipe from a site does not
  /// re-read it.
  final Map<String, RobotsTxt> _robots = <String, RobotsTxt>{};

  /// The product token robots.txt groups are matched against: "FoodManagerApp" from "FoodManagerApp/0.1 (...)".
  String get _agentToken => userAgent.split(RegExp(r'[/ ]')).first;

  bool _schemeOk(Uri url) => url.scheme == 'https' || (allowHttp && url.scheme == 'http');

  @override
  Future<PageResult> fetch(Uri url) async {
    final HttpClient client = HttpClient()
      ..userAgent = userAgent
      ..connectionTimeout = timeout
      ..autoUncompress = true;
    try {
      Uri current = url;
      for (int hop = 0; hop <= maxRedirects; hop++) {
        if (!_schemeOk(current) || current.host.isEmpty) {
          return const PageResult.failed(PageFailure.blocked);
        }
        final PageFailure? robotsProblem = await _checkRobots(client, current);
        if (robotsProblem != null) return PageResult.failed(robotsProblem);

        final HttpClientRequest request = await client.getUrl(current).timeout(timeout);
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml');
        final HttpClientResponse response = await request.close().timeout(timeout);

        if (response.isRedirect) {
          final String? location = response.headers.value(HttpHeaders.locationHeader);
          await response.drain<void>();
          final Uri? next = location == null ? null : current.resolve(location);
          if (next == null) return const PageResult.failed(PageFailure.notFound);
          current = next;
          continue;
        }
        return await _read(response).timeout(timeout);
      }
      return const PageResult.failed(PageFailure.notFound); // too many redirects
    } on TimeoutException {
      return const PageResult.failed(PageFailure.unavailable);
    } on SocketException {
      return const PageResult.failed(PageFailure.unavailable);
    } on HandshakeException {
      return const PageResult.failed(PageFailure.unavailable);
    } on HttpException {
      return const PageResult.failed(PageFailure.unavailable);
    } catch (error, stack) {
      onError?.call(error, stack, errorArea);
      return const PageResult.failed(PageFailure.unavailable);
    } finally {
      client.close(force: true);
    }
  }

  Future<PageResult> _read(HttpClientResponse response) async {
    final int status = response.statusCode;
    if (status == 404 || status == 410) {
      await response.drain<void>();
      return const PageResult.failed(PageFailure.notFound);
    }
    if (status == 429 || status >= 500) {
      await response.drain<void>();
      return const PageResult.failed(PageFailure.unavailable);
    }
    if (status < 200 || status >= 300) {
      await response.drain<void>();
      return const PageResult.failed(PageFailure.blocked);
    }
    final String type = (response.headers.contentType?.mimeType ?? '').toLowerCase();
    if (!type.contains('html')) {
      await response.drain<void>();
      return const PageResult.failed(PageFailure.notFound);
    }
    final BytesBuilder bytes = BytesBuilder(copy: false);
    await for (final List<int> chunk in response) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) return const PageResult.failed(PageFailure.notFound);
    }
    return PageResult.ok(utf8.decode(bytes.takeBytes(), allowMalformed: true));
  }

  /// Null when [url] may be fetched; otherwise why not. A missing robots.txt (4xx) allows
  /// everything; one that errors (5xx) or cannot be reached means we do not fetch (RFC 9309).
  Future<PageFailure?> _checkRobots(HttpClient client, Uri url) async {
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
        return PageFailure.unavailable;
      }
      _robots[origin] = rules;
    }
    final String path = url.path.isEmpty ? '/' : url.path;
    return rules.allows(_agentToken, url.hasQuery ? '$path?${url.query}' : path) ? null : PageFailure.blocked;
  }
}

/// A scripted [PageFetcher] for tests and previews.
class FakePageFetcher implements PageFetcher {
  FakePageFetcher({this.result, this.delay = Duration.zero});

  /// What fetches return.
  PageResult? result;
  Duration delay;

  /// Every address asked for, in order.
  final List<Uri> calls = <Uri>[];

  @override
  Future<PageResult> fetch(Uri url) async {
    calls.add(url);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return result ?? const PageResult.failed(PageFailure.notFound);
  }
}
