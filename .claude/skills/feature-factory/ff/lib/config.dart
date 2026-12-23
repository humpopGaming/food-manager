import 'dart:io';

import 'package:yaml/yaml.dart';

const configPath = '.claude/feature-factory.yml';
const modelChoices = ['opus', 'sonnet', 'haiku'];
const modelRoles = [
  'research', 'spec', 'code', 'tests', 'review_code', 'review_ux', //
  'security', 'triage', 'fixer', 'final_review', 'status', 'release',
];

/// One thing wrong with the setup, rendered as `key: message — fix`.
class Problem {
  final String key;
  final String message;
  final String? fix;
  const Problem(this.key, this.message, [this.fix]);

  Map<String, Object?> toJson() => {'key': key, 'message': message, 'fix': fix};

  @override
  String toString() => fix == null ? '$key: $message' : '$key: $message — $fix';
}

class CommandSpec {
  final String run;
  final String? cwd;
  final List<String> whenChanged;
  final String? lcov;
  const CommandSpec(this.run, {this.cwd, this.whenChanged = const [], this.lcov});
}

class ConfigResult {
  final FactoryConfig? config;
  final List<Problem> problems;
  const ConfigResult(this.config, this.problems);
  bool get ok => problems.isEmpty;
}

String substitute(String command, {String? branch, String? base}) {
  var s = command;
  if (branch != null) s = s.replaceAll('{branch}', branch);
  if (base != null) s = s.replaceAll('{base}', base);
  return s;
}

// ---- schema -------------------------------------------------------------

enum _T { str, int, list, cmd, cmdList, model, map }

class _K {
  final _T type;
  final bool required;
  final Map<String, _K>? children;
  const _K(this.type, {this.required = true, this.children});
}

const _cmd = _K(_T.cmd);
const _optCmd = _K(_T.cmd, required: false);
const _str = _K(_T.str);
const _optStr = _K(_T.str, required: false);
const _list = _K(_T.list);
const _optList = _K(_T.list, required: false);
const _optInt = _K(_T.int, required: false);

final _schema = <String, _K>{
  'schema': _K(_T.int),
  'app': _K(_T.map, children: {
    'name': _str,
    'flutter_dir': _str,
    'design_doc': _optStr,
    'release_checklist': _optStr,
    'constitution': _str,
  }),
  'worktrees_dir': _str,
  'tests': _K(_T.map, children: {
    'unit': _K(_T.cmdList),
    'analyze': _cmd,
    'secret_scan': _cmd,
    'coverage': _optCmd,
  }),
  'device': _K(_T.map, children: {
    'avd': _str,
    'suites': _str,
    'test_args': _optStr,
    'required_when_changed': _optList,
    'local_files': _optList,
    'local_api_suites': _optList,
    'boot': _optStr,
    'boot_timeout_seconds': _optInt,
  }),
  'local_api': _K(_T.map, children: {
    'start': _str,
    'emulator_url': _str,
    'health_url': _str,
    'startup_timeout_seconds': _optInt,
  }),
  'dev': _K(_T.map, children: {
    'api_base_url': _str,
  }),
  'backend': _K(_T.map, children: {
    'paths': _list,
    'infra_paths': _optList,
  }),
  'release': _K(_T.map, children: {
    'dev_workflow': _str,
    'prod_workflow': _str,
    'build_number_offset': _optInt,
    'build_number_multiplier': _optInt,
    'dev_ignored_paths': _optList,
    'prod_api_base_url': _str,
  }),
  'research': _K(_T.map, required: false, children: {'max_pages': _optInt}),
  'fix_loop': _K(_T.map, required: false, children: {'cap': _optInt, 'stall_rounds': _optInt}),
  'locks': _K(_T.map, required: false, children: {'stale_after_minutes': _optInt}),
  'gates': _K(_T.map, required: false, children: {'approvers': _optList}),
  'models': _K(_T.map, children: {for (final r in modelRoles) r: _K(_T.model)}),
};

const _cmdKeys = {'run', 'cwd', 'when_changed', 'lcov'};

/// Keys from the pre-2026-10-02 design, with what replaced them.
const _removed = {
  'dev.deploy': 'feature branches are never deployed to dev; pre-merge device runs use local_api',
  'dev.deploy_workflow': 'use release.dev_workflow (the workflow that deploys main to dev on merge)',
  'release.bump_workflow': 'the build number comes from release.dev_workflow; delete this key',
  'release.release_workflow': 'use release.prod_workflow (the factory only prints its command)',
  'backend.prod_deploy_command': 'prod is the release.prod_workflow handoff; delete this key',
  'backend.smoke_check': 'release.dev_workflow runs the smoke test; delete this key',
};

class _Validator {
  final problems = <Problem>[];

  void map(Map yaml, Map<String, _K> schema, String prefix) {
    for (final k in yaml.keys) {
      final gone = _removed['$prefix$k'];
      if (gone != null) {
        problems.add(Problem('$prefix$k', 'removed 2026-10-02', gone));
        continue;
      }
      if (!schema.containsKey(k)) {
        final hint = _closest('$k', schema.keys);
        problems.add(Problem('$prefix$k', 'unknown key', hint == null ? null : 'did you mean $hint?'));
      }
    }
    schema.forEach((key, spec) {
      final path = '$prefix$key';
      final v = yaml[key];
      if (v == null) {
        if (spec.required) problems.add(Problem(path, 'required', 'add it to $configPath'));
        return;
      }
      value(v, spec, path);
    });
  }

  void value(Object v, _K spec, String path) {
    if (v == 'TODO') {
      problems.add(Problem(path, 'not filled in', 'edit $configPath'));
      return;
    }
    switch (spec.type) {
      case _T.str:
        if (v is! String) problems.add(Problem(path, 'must be text'));
      case _T.int:
        if (v is! int) problems.add(Problem(path, 'must be a whole number'));
      case _T.list:
        if (v is! List) problems.add(Problem(path, 'must be a list'));
      case _T.model:
        if (!modelChoices.contains(v)) {
          problems.add(Problem(path, 'must be one of ${modelChoices.join(', ')}'));
        }
      case _T.cmd:
        command(v, path);
      case _T.cmdList:
        if (v is! List) {
          problems.add(Problem(path, 'must be a list of commands'));
        } else {
          for (var i = 0; i < v.length; i++) {
            command(v[i], '$path[$i]');
          }
        }
      case _T.map:
        if (v is! Map) {
          problems.add(Problem(path, 'must be a section'));
        } else {
          map(v, spec.children!, '$path.');
        }
    }
  }

  void command(Object? v, String path) {
    if (v is! Map || v['run'] is! String) {
      problems.add(Problem(path, 'must be a command with a run: line'));
      return;
    }
    if (v['run'] == 'TODO') problems.add(Problem('$path.run', 'not filled in', 'edit $configPath'));
    for (final k in v.keys) {
      if (!_cmdKeys.contains(k)) {
        final hint = _closest('$k', _cmdKeys);
        problems.add(Problem('$path.$k', 'unknown key', hint == null ? null : 'did you mean $hint?'));
      }
    }
  }
}

String? _closest(String key, Iterable<String> options) {
  String? best;
  var bestD = 4;
  for (final o in options) {
    final d = _distance(key, o);
    if (d < bestD) {
      bestD = d;
      best = o;
    }
  }
  return best;
}

int _distance(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = <int>[i];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur.add([prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y));
    }
    prev = cur;
  }
  return prev[b.length];
}

// ---- config -------------------------------------------------------------

class FactoryConfig {
  final Map raw;
  FactoryConfig._(this.raw);

  static ConfigResult load(String repoRoot) {
    final f = File('$repoRoot/$configPath');
    if (!f.existsSync()) {
      return const ConfigResult(null, [Problem('config', '$configPath not found', 'run /feature-factory setup')]);
    }
    return parse(f.readAsStringSync());
  }

  static ConfigResult parse(String text) {
    Object? doc;
    try {
      doc = loadYaml(text);
    } on YamlException catch (e) {
      return ConfigResult(null, [Problem('config', 'invalid YAML (${e.message})', 'fix $configPath')]);
    }
    if (doc is! Map) {
      return const ConfigResult(null, [Problem('config', 'invalid YAML (not a mapping)', 'fix $configPath')]);
    }
    final v = _Validator();
    if (doc['schema'] != null && doc['schema'] != 1) {
      v.problems.add(Problem('schema', 'unsupported version ${doc['schema']}', 'this ff understands schema 1'));
    }
    v.map(doc, _schema, '');
    final c = FactoryConfig._(doc);
    final prod = _norm(c.prodApiBaseUrl);
    for (final (key, url) in [
      ('dev.api_base_url', c._secRaw('dev', 'api_base_url')),
      ('local_api.emulator_url', c._secRaw('local_api', 'emulator_url')),
    ]) {
      if (url != null && url != 'TODO' && prod.isNotEmpty && prod != 'todo' && _host('$url') == _host(prod)) {
        v.problems.add(Problem(key, 'is the prod API — never allowed',
            'dev work must never target prod; use a dev or local URL'));
      }
    }
    return ConfigResult(v.problems.isEmpty ? c : null, v.problems);
  }

  /// True when [url] is the configured prod API (used to refuse device runs).
  bool isProdUrl(String url) => _host(url) == _host(prodApiBaseUrl);

  Object? _secRaw(String section, String key) => _sec(section)[key];

  /// Compared by host, so a port or a path never hides the prod API.
  static String _host(String u) {
    final h = Uri.tryParse(_norm(u))?.host ?? '';
    return h.isEmpty ? _norm(u) : h;
  }

  static String _norm(String u) => u.trim().toLowerCase().replaceAll(RegExp(r'/+$'), '');

  Map _sec(String k) => (raw[k] as Map?) ?? const {};

  static CommandSpec _cmdOf(Map m) => CommandSpec(
        m['run'] as String,
        cwd: m['cwd'] as String?,
        whenChanged: [...((m['when_changed'] as List?) ?? const []).map((e) => '$e')],
        lcov: m['lcov'] as String?,
      );

  String get appName => _sec('app')['name'] as String;
  String get flutterDir => _sec('app')['flutter_dir'] as String;
  String? get designDoc => _sec('app')['design_doc'] as String?;
  String? get releaseChecklist => _sec('app')['release_checklist'] as String?;
  String get constitution => _sec('app')['constitution'] as String;
  String get worktreesDir => raw['worktrees_dir'] as String;

  List<CommandSpec> get unitTests => [...(_sec('tests')['unit'] as List).map((e) => _cmdOf(e as Map))];
  CommandSpec get analyze => _cmdOf(_sec('tests')['analyze'] as Map);
  CommandSpec get secretScan => _cmdOf(_sec('tests')['secret_scan'] as Map);
  CommandSpec? get coverage {
    final m = _sec('tests')['coverage'];
    return m == null ? null : _cmdOf(m as Map);
  }

  String get avd => _sec('device')['avd'] as String;
  String get deviceSuites => _sec('device')['suites'] as String;
  List<String> get deviceRequiredWhenChanged => _strings(_sec('device')['required_when_changed']);
  /// Gitignored, maintainer-supplied files a device build needs (e.g.
  /// `google-services.json`) that `git worktree add` never copies because
  /// they're untracked — `beginRun` copies these from the main checkout into
  /// every new run's worktree so device suites don't fail on a missing file
  /// that already exists on this machine.
  List<String> get deviceLocalFiles => _strings(_sec('device')['local_files']);
  /// Suites that use the API's Development-only endpoints, which a deployed API
  /// answers with 404. On a dev run they use the local API built from the dev
  /// build's commit; every other suite uses the dev API. Never a way to skip one.
  List<String> get deviceLocalApiSuites => _strings(_sec('device')['local_api_suites']);
  String? get deviceBoot => _sec('device')['boot'] as String?;
  List<String> get deviceTestArgs =>
      '${_sec('device')['test_args'] ?? ''}'.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  Duration get deviceBootTimeout => Duration(seconds: (_sec('device')['boot_timeout_seconds'] as int?) ?? 300);

  String get localApiStart => _sec('local_api')['start'] as String;
  String get localApiEmulatorUrl => '${_sec('local_api')['emulator_url']}';
  String get localApiHealthUrl => '${_sec('local_api')['health_url']}';
  Duration get localApiStartupTimeout =>
      Duration(seconds: (_sec('local_api')['startup_timeout_seconds'] as int?) ?? 180);

  String get devApiBaseUrl => '${_sec('dev')['api_base_url']}';

  List<String> get backendPaths => _strings(_sec('backend')['paths']);
  List<String> get infraPaths => _strings(_sec('backend')['infra_paths']);

  String get devWorkflow => _sec('release')['dev_workflow'] as String;
  String get prodWorkflow => _sec('release')['prod_workflow'] as String;
  int get buildNumberOffset => (_sec('release')['build_number_offset'] as int?) ?? 0;
  int get buildNumberMultiplier => (_sec('release')['build_number_multiplier'] as int?) ?? 1;

  /// The version code the dev workflow gives its run number [run].
  int devBuildNumber(int run) => (buildNumberOffset + run) * buildNumberMultiplier;
  List<String> get devIgnoredPaths => _sec('release')['dev_ignored_paths'] == null
      ? const ['**.md', 'specs/**', 'docs/**']
      : _strings(_sec('release')['dev_ignored_paths']);
  String get prodApiBaseUrl => '${_sec('release')['prod_api_base_url'] ?? ''}';

  int get maxPages => (_sec('research')['max_pages'] as int?) ?? 15;
  int get fixLoopCap => (_sec('fix_loop')['cap'] as int?) ?? 3;
  int get stallRounds => (_sec('fix_loop')['stall_rounds'] as int?) ?? 2;
  Duration get staleAfter => Duration(minutes: (_sec('locks')['stale_after_minutes'] as int?) ?? 120);
  List<String> get approvers => _strings(_sec('gates')['approvers']);

  Map<String, String> get models => {for (final e in _sec('models').entries) '${e.key}': '${e.value}'};

  List<String> get workflows => [devWorkflow, prodWorkflow];

  static List<String> _strings(Object? v) => [...((v as List?) ?? const []).map((e) => '$e')];
}
