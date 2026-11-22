import 'dart:math';

/// Waits between attempts: roughly half a second, then a second and a half, plus jitter. That is
/// at most ~2.5 s of extra waiting before the caller sees the failure it would have seen anyway.
const List<Duration> kThrottleRetryDelays = <Duration>[Duration(milliseconds: 500), Duration(milliseconds: 1500)];

final Random _defaultRandom = Random();

/// Whether an HTTP status is worth retrying straight away.
///
/// 429 and 503 are what API Gateway answers when the backend is throttled or briefly unavailable:
/// the request did not run, so repeating it is safe for any method. 502 and 504 can mean the
/// backend did run (and only the reply was lost), so they are retried for GET only.
bool isRetryableStatus(int statusCode, String method) {
  if (statusCode == 429 || statusCode == 503) return true;
  if (statusCode == 502 || statusCode == 504) return method.toUpperCase() == 'GET';
  return false;
}

/// Runs [attempt] and, when it throws an error [isTransient] accepts, tries again after each of
/// [delays] (so `delays.length + 1` attempts in all), then rethrows the last error unchanged.
///
/// Only a *received* "busy" answer is retried. A timeout or a missing connection is not: on a slow
/// or absent connection, retrying would only make the wait longer, and those are handled by the
/// callers' own offline paths.
///
/// A random 0-50% is added to every wait so a burst of phones that were all refused together does
/// not come back together and get refused again. [random] and [wait] exist for tests.
Future<T> retryTransient<T>(
  Future<T> Function() attempt, {
  required bool Function(Object error) isTransient,
  List<Duration> delays = kThrottleRetryDelays,
  Random? random,
  Future<void> Function(Duration)? wait,
}) async {
  for (int i = 0;; i++) {
    try {
      return await attempt();
    } catch (error) {
      if (i >= delays.length || !isTransient(error)) rethrow;
      final Duration base = delays[i];
      final Duration jitter = Duration(milliseconds: (random ?? _defaultRandom).nextInt(base.inMilliseconds ~/ 2 + 1));
      await (wait ?? (Duration d) => Future<void>.delayed(d))(base + jitter);
    }
  }
}
