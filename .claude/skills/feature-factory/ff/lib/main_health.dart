import 'github.dart';
import 'labels.dart';
import 'run_state.dart';

String _short(String sha) => sha.length > 7 ? sha.substring(0, 7) : sha;

/// Whether `main` is known to fail the device suites on dev (research R18).
/// Lives on GitHub — one open issue labelled `factory:main-regression` — so
/// every clone and session sees the same answer.
class MainHealth {
  final GitHub gh;
  MainHealth(this.gh);

  Future<IssueSummary?> get() async =>
      (await gh.openIssues()).where((i) => i.labels.contains(mainRegressionLabel)).firstOrNull;

  String _report(int build, String sha, List<SuiteResult> failed, String runUrl, int foundBy) {
    final b = StringBuffer()
      ..writeln('Dev build **$build** (commit `${_short(sha)}`, [Deploy to Dev run]($runUrl)) fails the device '
          'suites. Found by the Feature Factory run for #$foundBy.')
      ..writeln()
      ..writeln('Every feature is held at Gate 3 until a fix is merged and a later dev build passes.')
      ..writeln();
    for (final f in failed) {
      b
        ..writeln('### `${f.suite}`')
        ..writeln()
        ..writeln('```text')
        ..writeln(f.failure ?? '(no output)')
        ..writeln('```')
        ..writeln();
    }
    return b.toString();
  }

  /// Opens the issue, or updates the open one. Returns its number.
  Future<int> set({required int build, required String sha, required List<SuiteResult> failed,
      required String runUrl, required int foundBy}) async {
    final report = _report(build, sha, failed, runUrl, foundBy);
    final open = await get();
    if (open != null) {
      await gh.upsertMarkedComment(open.number, 'main-health', 'Latest: build $build still fails.\n\n$report');
      return open.number;
    }
    return gh.createIssue(
      title: 'Regression on main: dev build $build fails the device suites',
      body: report,
      labels: [mainRegressionLabel],
    );
  }

  /// Closes the open issue, if any, saying which build passed. Returns its number.
  Future<int?> clear({required int build, required String sha}) async {
    final open = await get();
    if (open == null) return null;
    await gh.upsertMarkedComment(open.number, 'main-health',
        'Fixed: dev build $build passes (commit `${_short(sha)}`). Features are no longer held.');
    await gh.closeIssue(open.number);
    return open.number;
  }
}
