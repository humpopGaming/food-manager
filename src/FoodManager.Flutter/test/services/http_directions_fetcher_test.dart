import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/recipe_directions_parser.dart';

/// A tiny local web server standing in for a recipe site.
class _Site {
  _Site(this.server) {
    server.listen(_handle);
  }

  final HttpServer server;
  final List<String> requested = <String>[];
  final List<String?> userAgents = <String?>[];
  String robots = 'User-agent: *\nDisallow: /private/\n';
  int robotsStatus = 200;
  Duration delay = Duration.zero;
  Map<String, FutureOr<void> Function(HttpResponse)> pages = <String, FutureOr<void> Function(HttpResponse)>{};

  static Future<_Site> start() async => _Site(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  Uri url(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  Future<void> _handle(HttpRequest req) async {
    requested.add(req.uri.path);
    userAgents.add(req.headers.value('user-agent'));
    final HttpResponse res = req.response;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (req.uri.path == '/robots.txt') {
      res.statusCode = robotsStatus;
      res.write(robots);
      await res.close();
      return;
    }
    final FutureOr<void> Function(HttpResponse)? page = pages[req.uri.path];
    if (page == null) {
      res.statusCode = 404;
      await res.close();
      return;
    }
    await page(res);
    await res.close();
  }

  Future<void> stop() => server.close(force: true);
}

String _recipePage(List<String> steps) => '<html><script type="application/ld+json">${jsonEncode(<String, Object?>{
          '@type': 'Recipe',
          'recipeInstructions': steps
        })}</script></html>';

void main() {
  late _Site site;
  setUp(() async => site = await _Site.start());
  tearDown(() => site.stop());

  DirectionsFetcher fetcher({Duration timeout = const Duration(seconds: 5), int maxBytes = 3 * 1024 * 1024}) =>
      HttpDirectionsFetcher(allowHttp: true, timeout: timeout, maxBytes: maxBytes, userAgent: 'FoodManagerApp/test');

  void serve(String path, String html, {String type = 'text/html; charset=utf-8'}) {
    site.pages[path] = (HttpResponse res) {
      res.headers.contentType = ContentType.parse(type);
      res.write(html);
    };
  }

  test('fetches a page and returns its directions', () async {
    serve('/recipes/a', _recipePage(<String>['Mix.', 'Bake.']));
    final DirectionsResult r = await fetcher().fetch(site.url('/recipes/a'));
    expect(r.failure, isNull);
    expect(r.steps!.map((DirectionStep s) => s.text).toList(), <String>['Mix.', 'Bake.']);
  });

  test('identifies itself with its own user agent, never a browser one', () async {
    serve('/recipes/a', _recipePage(<String>['Mix.']));
    await fetcher().fetch(site.url('/recipes/a'));
    expect(site.userAgents, everyElement('FoodManagerApp/test'));
  });

  test('reads robots.txt first, and does not fetch the page when it is disallowed', () async {
    serve('/private/a', _recipePage(<String>['Secret.']));
    final DirectionsResult r = await fetcher().fetch(site.url('/private/a'));
    expect(r.failure, DirectionsFailure.blocked);
    expect(site.requested, <String>['/robots.txt']);
  });

  test('a missing robots.txt (404) means allowed', () async {
    site.robotsStatus = 404;
    serve('/recipes/a', _recipePage(<String>['Mix.']));
    expect((await fetcher().fetch(site.url('/recipes/a'))).steps, isNotNull);
  });

  test('a robots.txt that errors (500) means we do not fetch, and the user can retry', () async {
    site.robotsStatus = 500;
    serve('/recipes/a', _recipePage(<String>['Mix.']));
    final DirectionsResult r = await fetcher().fetch(site.url('/recipes/a'));
    expect(r.failure, DirectionsFailure.unavailable);
    expect(site.requested, <String>['/robots.txt']);
  });

  test('robots.txt is read once per site, not once per page', () async {
    serve('/recipes/a', _recipePage(<String>['Mix.']));
    serve('/recipes/b', _recipePage(<String>['Bake.']));
    final DirectionsFetcher f = fetcher();
    await f.fetch(site.url('/recipes/a'));
    await f.fetch(site.url('/recipes/b'));
    expect(site.requested.where((String p) => p == '/robots.txt').length, 1);
  });

  test('a page that is not there is notFound', () async {
    expect((await fetcher().fetch(site.url('/recipes/gone'))).failure, DirectionsFailure.notFound);
  });

  test('a page that refuses us (403) is blocked, not retried', () async {
    site.pages['/recipes/a'] = (HttpResponse res) => res.statusCode = 403;
    expect((await fetcher().fetch(site.url('/recipes/a'))).failure, DirectionsFailure.blocked);
  });

  test('a server error or rate limit is unavailable (try again later)', () async {
    site.pages['/recipes/a'] = (HttpResponse res) => res.statusCode = 503;
    expect((await fetcher().fetch(site.url('/recipes/a'))).failure, DirectionsFailure.unavailable);
    site.pages['/recipes/b'] = (HttpResponse res) => res.statusCode = 429;
    expect((await fetcher().fetch(site.url('/recipes/b'))).failure, DirectionsFailure.unavailable);
  });

  test('a page with no recipe data is notFound', () async {
    serve('/recipes/a', '<html><body>Just a blog post</body></html>');
    expect((await fetcher().fetch(site.url('/recipes/a'))).failure, DirectionsFailure.notFound);
  });

  test('something that is not HTML is notFound', () async {
    serve('/recipes/a', '{"a":1}', type: 'application/json');
    expect((await fetcher().fetch(site.url('/recipes/a'))).failure, DirectionsFailure.notFound);
  });

  test('a response over the size limit is notFound', () async {
    serve('/recipes/a', _recipePage(<String>['x' * 5000]));
    expect((await fetcher(maxBytes: 1000).fetch(site.url('/recipes/a'))).failure, DirectionsFailure.notFound);
  });

  test('a slow site times out as unavailable', () async {
    serve('/recipes/a', _recipePage(<String>['Mix.']));
    site.delay = const Duration(seconds: 2);
    final DirectionsResult r = await fetcher(timeout: const Duration(milliseconds: 300)).fetch(site.url('/recipes/a'));
    expect(r.failure, DirectionsFailure.unavailable);
  });

  test('no connection is unavailable', () async {
    final Uri dead = site.url('/recipes/a');
    await site.stop();
    expect((await fetcher().fetch(dead)).failure, DirectionsFailure.unavailable);
    site = await _Site.start(); // so tearDown has something to stop
  });

  test('redirects are followed, and each hop is checked against robots.txt', () async {
    site.pages['/recipes/old'] = (HttpResponse res) {
      res.statusCode = 301;
      res.headers.set('location', '/recipes/new');
    };
    serve('/recipes/new', _recipePage(<String>['Moved.']));
    expect((await fetcher().fetch(site.url('/recipes/old'))).steps!.single.text, 'Moved.');

    site.pages['/recipes/sneaky'] = (HttpResponse res) {
      res.statusCode = 302;
      res.headers.set('location', '/private/x');
    };
    serve('/private/x', _recipePage(<String>['Secret.']));
    expect((await fetcher().fetch(site.url('/recipes/sneaky'))).failure, DirectionsFailure.blocked);
  });

  test('an endless redirect chain stops', () async {
    site.pages['/recipes/loop'] = (HttpResponse res) {
      res.statusCode = 302;
      res.headers.set('location', '/recipes/loop');
    };
    expect((await fetcher().fetch(site.url('/recipes/loop'))).failure, DirectionsFailure.notFound);
  });

  test('only https is allowed unless the test switch is on, and other schemes are refused', () async {
    serve('/recipes/a', _recipePage(<String>['Mix.']));
    final DirectionsFetcher strict = HttpDirectionsFetcher(userAgent: 'FoodManagerApp/test');
    expect((await strict.fetch(site.url('/recipes/a'))).failure, DirectionsFailure.blocked);
    expect((await strict.fetch(Uri.parse('file:///etc/passwd'))).failure, DirectionsFailure.blocked);
    expect((await strict.fetch(Uri.parse('ftp://example.com/a'))).failure, DirectionsFailure.blocked);
    expect(site.requested, isEmpty, reason: 'nothing was sent');
  });
}
