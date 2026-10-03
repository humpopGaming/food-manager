import 'dart:convert';
import 'dart:io';

import 'clock.dart';

class DevBuildResult {
  final int build;
  final String sha;
  final bool passed;
  final int issue;
  final DateTime at;
  DevBuildResult(this.build, this.sha, this.passed, this.issue, this.at);
}

/// Results of full device-suite runs against dev builds, kept in the git
/// common dir (research R12/R17). Another feature in the same build reuses
/// the result instead of re-running the suite; each suite's last passing
/// build tells a pre-existing failure apart from a new one.
class DevRuns {
  final String commonDir;
  final Clock clock;
  DevRuns(this.commonDir, this.clock);

  File get _file => File('$commonDir/feature-factory/dev-runs.json');

  Map<String, dynamic> _load() =>
      _file.existsSync() ? jsonDecode(_file.readAsStringSync()) as Map<String, dynamic> : {'builds': {}, 'suites': {}};

  void _save(Map<String, dynamic> j) {
    _file.parent.createSync(recursive: true);
    _file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(j));
  }

  void record({required int build, required String sha, required bool passed, required List<String> suites,
      required int issue}) {
    final j = _load();
    final at = clock.now().toUtc().toIso8601String();
    (j['builds'] as Map)['$build'] = {'sha': sha, 'passed': passed, 'issue': issue, 'at': at};
    if (passed) {
      for (final s in suites) {
        (j['suites'] as Map)[s] = {'sha': sha, 'build': build, 'at': at};
      }
    }
    _save(j);
  }

  DevBuildResult? forBuild(int build) {
    final b = (_load()['builds'] as Map)['$build'] as Map?;
    return b == null ? null : DevBuildResult(build, b['sha'], b['passed'], b['issue'], DateTime.parse(b['at']));
  }

  ({String sha, int build})? lastPassedOnMain(String suite) {
    final s = (_load()['suites'] as Map)[suite] as Map?;
    return s == null ? null : (sha: s['sha'] as String, build: s['build'] as int);
  }
}
