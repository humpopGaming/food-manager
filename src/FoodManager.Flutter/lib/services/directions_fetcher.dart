import 'error_reporting_service.dart';
import 'page_fetcher.dart';
import 'recipe_directions_parser.dart';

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

/// Gets directions by reading the page from the phone itself (see [HttpPageFetcher]: robots.txt,
/// an honest User-Agent, https only, size and redirect limits), then reading its schema.org
/// `Recipe` data.
class HttpDirectionsFetcher implements DirectionsFetcher {
  HttpDirectionsFetcher({
    String userAgent = HttpPageFetcher.defaultUserAgent,
    Duration timeout = const Duration(seconds: 15),
    int maxBytes = 3 * 1024 * 1024,
    int maxRedirects = 3,
    bool allowHttp = false,
    ErrorReporter? onError,
    PageFetcher? pages,
  }) : _pages = pages ??
            HttpPageFetcher(
              userAgent: userAgent,
              timeout: timeout,
              maxBytes: maxBytes,
              maxRedirects: maxRedirects,
              allowHttp: allowHttp,
              errorArea: 'recipes.directions',
              onError: onError,
            );

  final PageFetcher _pages;

  @override
  Future<DirectionsResult> fetch(Uri url) async {
    final PageResult page = await _pages.fetch(url);
    final String? html = page.html;
    if (html == null) {
      return DirectionsResult.failed(switch (page.failure!) {
        PageFailure.unavailable => DirectionsFailure.unavailable,
        PageFailure.blocked => DirectionsFailure.blocked,
        PageFailure.notFound => DirectionsFailure.notFound,
      });
    }
    final List<DirectionStep>? steps = extractDirections(html);
    return steps == null ? const DirectionsResult.failed(DirectionsFailure.notFound) : DirectionsResult.found(steps);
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
