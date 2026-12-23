import 'dart:io';

import 'clock.dart';
import 'config.dart';
import 'process.dart';
import 'run_state.dart';

const _failureLines = 40;

class ProdUrlRefused implements Exception {
  final String url;
  ProdUrlRefused(this.url);
  @override
  String toString() => 'refused: $url is the prod API — device runs never target prod';
}

/// Runs the full device suite (research R17): every `*_test.dart` under
/// `device.suites`, one at a time, recording each result as it finishes.
class RegressionRunner {
  final FactoryConfig config;
  final ProcessRunner proc;
  final Clock clock;
  final String flutterDir;
  RegressionRunner({required this.config, required this.proc, required this.clock, required this.flutterDir});

  String get _suitesDir => config.deviceSuites.replaceAll(RegExp(r'/+$'), '');

  List<String> discover() {
    final dir = Directory('$flutterDir/$_suitesDir');
    if (!dir.existsSync()) return const [];
    final base = flutterDir.replaceAll(r'\', '/');
    return [
      for (final f in dir.listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('_test.dart')) f.path.replaceAll(r'\', '/').substring(base.length + 1),
    ]..sort();
  }

  /// The API [suite] runs against (see `device.local_api_suites`).
  String urlFor(String suite, RegressionRun run) =>
      run.target == 'dev' && config.deviceLocalApiSuites.contains(suite) ? config.localApiEmulatorUrl : run.url;

  /// Runs every suite in [run] that has no result yet. Stops starting new
  /// suites once [budget] has passed, so one call fits a shell timeout.
  Future<void> runAll(RegressionRun run, {required String serial, Duration? budget, void Function()? onSuiteDone}) async {
    for (final url in {run.url, for (final s in run.remaining) urlFor(s, run)}) {
      if (config.isProdUrl(url)) throw ProdUrlRefused(url);
    }
    final started = clock.now();
    for (final suite in run.remaining) {
      if (budget != null && clock.now().difference(started) >= budget) return;
      final t0 = clock.now();
      final url = urlFor(suite, run);
      final r = await proc.run('flutter', [
        'test', ...config.deviceTestArgs, suite, '-d', serial, '--dart-define=API_BASE_URL=$url',
      ], cwd: flutterDir);
      run.record(SuiteResult(suite,
          passed: r.ok,
          url: url,
          durationMs: clock.now().difference(t0).inMilliseconds,
          failure: r.ok ? null : _tail('${r.stdout}\n${r.stderr}')));
      onSuiteDone?.call();
    }
  }

  static String _tail(String s) {
    final lines = s.trimRight().split(RegExp(r'\r?\n'));
    return lines.skip(lines.length > _failureLines ? lines.length - _failureLines : 0).join('\n');
  }
}
