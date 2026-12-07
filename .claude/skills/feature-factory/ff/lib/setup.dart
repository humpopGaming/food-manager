import 'dart:io';

import 'package:yaml/yaml.dart';

import 'config.dart';
import 'doctor.dart';
import 'github.dart';
import 'labels.dart';

class SetupResult {
  final String draft;
  final List<String> todo;
  final List<String> labelsToCreate;
  final List<String> files;
  SetupResult(this.draft, this.todo, this.labelsToCreate, this.files);

  Map<String, Object?> toJson() =>
      {'configDraft': draft, 'todo': todo, 'labelsToCreate': labelsToCreate, 'files': files};
}

const _skipDirs = {'.dart_tool', 'build', '.git', '.claude', 'node_modules', '.venv', 'ios', 'android'};

/// Shallowest pubspec.yaml that depends on the Flutter SDK, relative to [root].
String? _findFlutterDir(Directory root) {
  var level = [root];
  for (var depth = 0; depth < 5 && level.isNotEmpty; depth++) {
    final next = <Directory>[];
    for (final d in level) {
      final pub = File('${d.path}/pubspec.yaml');
      if (pub.existsSync() && RegExp(r'sdk:\s*flutter').hasMatch(pub.readAsStringSync())) {
        final rel = d.path.substring(root.path.length).replaceAll(r'\', '/');
        return rel.startsWith('/') ? rel.substring(1) : rel;
      }
      for (final e in d.listSync().whereType<Directory>()) {
        final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (!_skipDirs.contains(name) && !name.startsWith('.')) next.add(e);
      }
    }
    level = next..sort((a, b) => a.path.compareTo(b.path));
  }
  return null;
}

class _Workflow {
  final String file;
  final String name;
  final Map? on;
  _Workflow(this.file, this.name, this.on);
}

List<_Workflow> _readWorkflows(Directory dir) {
  if (!dir.existsSync()) return const [];
  final out = <_Workflow>[];
  for (final f in dir.listSync().whereType<File>()) {
    final file = f.uri.pathSegments.last;
    if (!file.endsWith('.yml') && !file.endsWith('.yaml')) continue;
    Object? doc;
    try {
      doc = loadYaml(f.readAsStringSync());
    } on YamlException {
      continue;
    }
    if (doc is! Map) continue;
    final on = doc['on'] ?? doc[true]; // YAML 1.1 reads a bare `on:` key as true
    out.add(_Workflow(file, '${doc['name'] ?? ''}', on is Map ? on : null));
  }
  return out..sort((a, b) => a.file.compareTo(b.file));
}

/// Workflows whose `name:` starts with [prefix] (case-insensitive), by file name.
List<String> _named(List<_Workflow> wfs, String prefix) =>
    [for (final w in wfs) if (w.name.toLowerCase().startsWith(prefix)) w.file];

/// The dev workflow's `on.push.paths-ignore`, as written in the workflow.
List<String>? _ignoredPaths(List<_Workflow> wfs, String file) {
  final push = wfs.where((w) => w.file == file).firstOrNull?.on?['push'];
  final ignored = push is Map ? push['paths-ignore'] : null;
  return ignored is List ? [for (final p in ignored) '$p'] : null;
}

String _yamlList(List<String> items) => '[${items.map((i) => "'$i'").join(', ')}]';

/// Drafts `.claude/feature-factory.yml` from the repo; with [write], also writes
/// it (only if absent), the issue form (only if absent) and missing labels.
Future<SetupResult> runSetup({
  required String repoRoot,
  required String templatesDir,
  required GitHub github,
  bool write = false,
  String? repoName,
}) async {
  final root = Directory(repoRoot);
  bool exists(String rel) => FileSystemEntity.typeSync('$repoRoot/$rel') != FileSystemEntityType.notFound;
  final todo = <String>[];
  String orTodo(String key, String? v) {
    if (v == null) todo.add(key);
    return v ?? 'TODO';
  }

  /// One match is used; none or several leave a TODO that names the candidates.
  String pick(String key, List<String> matches) {
    if (matches.length == 1) return matches.single;
    todo.add(matches.isEmpty ? key : '$key (one of ${matches.join(', ')})');
    return 'TODO';
  }

  final name = repoName ?? root.absolute.uri.pathSegments.where((s) => s.isNotEmpty).last;
  final flutterDir = orTodo('app.flutter_dir', _findFlutterDir(root));
  final wfs = _readWorkflows(Directory('$repoRoot/.github/workflows'));
  final devWorkflow = pick('release.dev_workflow', _named(wfs, 'deploy to dev'));
  final prodWorkflow = pick('release.prod_workflow', _named(wfs, 'promote to prod'));
  final ignored = devWorkflow == 'TODO' ? null : _ignoredPaths(wfs, devWorkflow);
  final sln = root.listSync().whereType<File>().map((f) => f.uri.pathSegments.last)
      .where((n) => n.endsWith('.slnx') || n.endsWith('.sln')).firstOrNull;
  for (final k in ['device.avd', 'local_api.start', 'local_api.health_url', 'dev.api_base_url',
      'backend.paths', 'release.prod_api_base_url']) {
    todo.add(k);
  }

  final draft = StringBuffer()
    ..writeln('# Feature Factory config — see specs/021-feature-factory/contracts/config-schema.md')
    ..writeln('# Drafted by `ff setup`. Replace every TODO, then run /feature-factory status.')
    ..writeln('schema: 1')
    ..writeln()
    ..writeln('app:')
    ..writeln('  name: $name')
    ..writeln('  flutter_dir: $flutterDir');
  if (exists('DESIGN.md')) draft.writeln('  design_doc: DESIGN.md');
  if (exists('RELEASE-CHECKLIST.md')) draft.writeln('  release_checklist: RELEASE-CHECKLIST.md');
  draft
    ..writeln('  constitution: .specify/memory/constitution.md')
    ..writeln()
    ..writeln('worktrees_dir: ../$name.worktrees')
    ..writeln()
    ..writeln('tests:')
    ..writeln('  unit:')
    ..writeln('    - { run: flutter test, cwd: $flutterDir }');
  if (sln != null) draft.writeln('    - { run: dotnet test $sln }');
  draft
    ..writeln('  analyze: { run: dart analyze --fatal-infos, cwd: $flutterDir }')
    ..writeln('  secret_scan: { run: "gitleaks detect --no-banner --log-opts={base}..HEAD" }')
    ..writeln('  coverage: { run: flutter test --coverage, cwd: $flutterDir, lcov: coverage/lcov.info }')
    ..writeln()
    ..writeln('device:')
    ..writeln('  avd: TODO                 # emulator -list-avds')
    ..writeln('  suites: integration_test/')
    ..writeln('  required_when_changed: []  # files whose change the Gate 3 summary calls out; every suite always runs')
    ..writeln()
    ..writeln('local_api:                   # the API built from the branch, for pre-merge device runs')
    ..writeln('  start: TODO               # e.g. dotnet run --project src/Api -- --environment Development')
    ..writeln('  emulator_url: https://10.0.2.2:5001  # the host as the Android emulator sees it')
    ..writeln('  health_url: TODO          # answers when the API is up, e.g. https://localhost:5001/health')
    ..writeln()
    ..writeln('dev:')
    ..writeln('  api_base_url: TODO        # the DEV API, for post-merge device runs — never prod')
    ..writeln()
    ..writeln('backend:')
    ..writeln('  paths: TODO               # e.g. [src/Api/, infra/] — called out in the Gate 3 summary')
    ..writeln('  infra_paths: [infra/]     # a change here stops with terraform commands for you to run')
    ..writeln()
    ..writeln('release:')
    ..writeln('  dev_workflow: $devWorkflow  # deploys main to dev on merge')
    ..writeln('  prod_workflow: $prodWorkflow  # printed for YOU to run; the factory never runs it')
    ..writeln('  build_number_offset: 0    # build N = (this + the dev workflow run number) * multiplier')
    ..writeln('  dev_ignored_paths: ${_yamlList(ignored ?? const ['**.md', 'specs/**', 'docs/**'])}')
    ..writeln('  prod_api_base_url: TODO   # only used to refuse it as a device-run URL')
    ..writeln()
    ..writeln('models:');
  const defaults = {
    'research': 'sonnet', 'spec': 'opus', 'code': 'sonnet', 'tests': 'haiku', 'review_code': 'sonnet',
    'review_ux': 'sonnet', 'security': 'opus', 'triage': 'opus', 'fixer': 'sonnet', 'final_review': 'opus',
    'status': 'haiku', 'release': 'haiku',
  };
  defaults.forEach((k, v) => draft.writeln('  $k: $v'));

  final have = await github.labelNames();
  final missingLabels = [for (final l in factoryLabels) if (!have.contains(l.name)) l];
  final files = <String>[];
  if (write) {
    if (!exists(configPath)) {
      File('$repoRoot/$configPath')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(draft.toString());
      files.add(configPath);
    }
    if (!exists(issueFormPath)) {
      File('$repoRoot/$issueFormPath')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(File('$templatesDir/feature-idea.yml').readAsStringSync());
      files.add(issueFormPath);
    }
    for (final l in missingLabels) {
      await github.createLabel(l);
    }
  }
  return SetupResult(draft.toString(), todo, [...missingLabels.map((l) => l.name)], files);
}
