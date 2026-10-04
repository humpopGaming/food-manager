import 'dart:convert';
import 'dart:io';

import 'config.dart';
import 'labels.dart';
import 'process.dart';

const issueFormPath = '.github/ISSUE_TEMPLATE/feature-idea.yml';

const _installHints = {
  'flutter': 'install Flutter: https://docs.flutter.dev/get-started/install',
  'dart': 'install Flutter (it ships dart)',
  // ff auto-adds the Android SDK's platform-tools/emulator folders to every subprocess's
  // PATH (see process.dart's androidSdkDirs/_withAndroidSdkPath) from ANDROID_HOME/
  // ANDROID_SDK_ROOT or the Windows default install path — this only fires when the SDK
  // genuinely isn't installed there either, so the fix is installing it, not editing PATH.
  'adb': r'install the Android SDK (expected under ANDROID_HOME, or %LOCALAPPDATA%\Android\Sdk on Windows)',
  'emulator': r'install the Android SDK (expected under ANDROID_HOME, or %LOCALAPPDATA%\Android\Sdk on Windows)',
  'gitleaks': 'winget install gitleaks',
  'firecrawl': 'npx -y firecrawl-cli init, then check with firecrawl --status',
  'gh': 'winget install GitHub.cli',
};

class DoctorReport {
  final List<Problem> problems;
  const DoctorReport(this.problems);
  bool get ok => problems.isEmpty;
  Map<String, Object?> toJson() =>
      {'ok': ok, 'problems': [...problems.map((p) => p.toJson())]};
}

/// Checks everything a run depends on, before anything is changed (FR-002).
class Doctor {
  final String repoRoot;
  final FactoryConfig config;
  final ProcessRunner proc;
  final String whichCmd;

  Doctor(this.repoRoot, this.config, this.proc, {String? whichCmd})
      : whichCmd = whichCmd ?? (Platform.isWindows ? 'where' : 'which');

  Future<DoctorReport> run() async {
    final problems = <Problem>[
      ..._paths(),
      ..._workflows(),
      ...await _tools(),
    ];
    final missingTools = problems.map((p) => p.key).toSet();
    if (!missingTools.contains('gh')) {
      problems.addAll(await _gh());
    }
    if (!missingTools.contains('emulator')) {
      problems.addAll(await _avd());
    }
    return DoctorReport(problems);
  }

  bool _exists(String rel) =>
      FileSystemEntity.typeSync('$repoRoot/$rel') != FileSystemEntityType.notFound;

  List<Problem> _paths() {
    final out = <Problem>[];
    if (!_exists(config.flutterDir)) {
      out.add(Problem('app.flutter_dir', '${config.flutterDir} does not exist'));
    } else if (!_exists('${config.flutterDir}/pubspec.yaml')) {
      out.add(Problem('app.flutter_dir', '${config.flutterDir} has no pubspec.yaml'));
    }
    void check(String key, String? rel) {
      if (rel != null && !_exists(rel)) out.add(Problem(key, '$rel does not exist'));
    }

    check('app.constitution', config.constitution);
    check('app.design_doc', config.designDoc);
    check('app.release_checklist', config.releaseChecklist);
    if (!_exists(issueFormPath)) {
      out.add(const Problem('issue form', '$issueFormPath missing', 'run /feature-factory setup'));
    }
    out.addAll(_localFiles());
    return out;
  }

  /// `device.local_files` (gitignored, maintainer-supplied inputs a device build
  /// needs, e.g. `google-services.json`) caught here rather than mid-pipeline: this
  /// runs before any worktree is created, so a genuinely missing file blocks with a
  /// clear fix instead of surfacing three stages later as an unexplained device-suite
  /// build failure (found 2026-10-04 — see feature-factory.yml's comment on this key).
  List<Problem> _localFiles() => [
        for (final rel in config.deviceLocalFiles)
          if (!_exists(rel))
            Problem('device.local_files', '$rel does not exist',
                'place the maintainer-supplied file at $rel in this checkout — it is gitignored, '
                    'so it is never created by cloning or pulling'),
      ];

  List<Problem> _workflows() => [
        for (final (key, wf) in [
          ('release.dev_workflow', config.devWorkflow),
          ('release.prod_workflow', config.prodWorkflow),
        ])
          if (!_exists('.github/workflows/$wf'))
            Problem(key, '$wf not found', 'expected in .github/workflows/'),
      ];

  Future<List<Problem>> _tools() async {
    final out = <Problem>[];
    for (final tool in _installHints.keys) {
      final r = await proc.run(whichCmd, [tool]);
      if (!r.ok) out.add(Problem(tool, 'not found on PATH', _installHints[tool]));
    }
    final apiTool = config.localApiStart.trim().split(RegExp(r'\s+')).first;
    if (!_installHints.containsKey(apiTool) && !(await proc.run(whichCmd, [apiTool])).ok) {
      out.add(Problem('local_api.start', '$apiTool not found on PATH', 'install it, or fix local_api.start'));
    }
    return out;
  }

  Future<List<Problem>> _gh() async {
    final auth = await proc.run('gh', ['auth', 'status']);
    if (!auth.ok) return const [Problem('gh', 'not signed in', 'run gh auth login')];
    final r = await proc.run('gh', ['label', 'list', '--limit', '200', '--json', 'name'], cwd: repoRoot);
    if (!r.ok) return [Problem('labels', 'could not list labels (${r.stderr.trim()})')];
    final have = {for (final l in jsonDecode(r.stdout) as List) (l as Map)['name']};
    final missing = [for (final l in factoryLabels) if (!have.contains(l.name)) l.name];
    return missing.isEmpty
        ? const []
        : [Problem('labels', 'missing ${missing.join(', ')}', 'run /feature-factory setup')];
  }

  Future<List<Problem>> _avd() async {
    final r = await proc.run('emulator', ['-list-avds']);
    final avds = r.stdout.split(RegExp(r'\r?\n')).map((l) => l.trim()).toSet();
    if (r.ok && avds.contains(config.avd)) return const [];
    return [Problem('device.avd', '${config.avd} not found', 'run emulator -list-avds')];
  }
}
