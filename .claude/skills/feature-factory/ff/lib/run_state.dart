import 'dart:convert';
import 'dart:io';

/// Pipeline stages in order (data-model.md).
enum Stage { research, spec, code, verify, review, fix, pr, release }

enum RunState {
  running('running'),
  waitingGate('waiting-gate'),
  waitingMerge('waiting-merge'),
  blocked('blocked'),
  released('released'),
  dropped('dropped');

  final String json;
  const RunState(this.json);
  static RunState parse(String s) => values.firstWhere((v) => v.json == s);
}

class InvalidTransition implements Exception {
  final RunState from;
  final RunState to;
  InvalidTransition(this.from, this.to);
  @override
  String toString() => 'InvalidTransition: ${from.json} -> ${to.json}';
}

const _allowed = {
  RunState.running: {
    RunState.running, RunState.waitingGate, RunState.waitingMerge, //
    RunState.blocked, RunState.released,
  },
  RunState.waitingGate: {RunState.running, RunState.dropped},
  RunState.waitingMerge: {RunState.running, RunState.dropped},
  RunState.blocked: {RunState.running, RunState.dropped},
  RunState.released: <RunState>{},
  RunState.dropped: <RunState>{},
};

String? _iso(DateTime? d) => d?.toUtc().toIso8601String();
DateTime? _date(Object? s) => s == null ? null : DateTime.parse(s as String);

class Blocked {
  final String code;
  final String reason;
  final String nextAction;
  final String? detailRef;
  final DateTime since;
  Blocked({required this.code, required this.reason, required this.nextAction, this.detailRef, required this.since});

  Map<String, Object?> toJson() =>
      {'code': code, 'reason': reason, 'nextAction': nextAction, 'detailRef': detailRef, 'since': _iso(since)};
  factory Blocked.fromJson(Map j) => Blocked(
      code: j['code'], reason: j['reason'], nextAction: j['nextAction'],
      detailRef: j['detailRef'], since: _date(j['since'])!);
}

class GateDecision {
  final int gate;
  final String command; // go | revise | drop
  final String notes;
  final String author;
  final String commentUrl;
  final int commentId;
  final DateTime at;
  GateDecision({required this.gate, required this.command, required this.notes, required this.author,
      required this.commentUrl, required this.commentId, required this.at});

  Map<String, Object?> toJson() => {
        'gate': gate, 'command': command, 'notes': notes, 'author': author,
        'commentUrl': commentUrl, 'commentId': commentId, 'at': _iso(at),
      };
  factory GateDecision.fromJson(Map j) => GateDecision(
      gate: j['gate'], command: j['command'], notes: j['notes'], author: j['author'],
      commentUrl: j['commentUrl'], commentId: j['commentId'], at: _date(j['at'])!);
}

class Finding {
  final String fingerprint;
  final String source;
  String severity;
  String summary;
  final String? file;
  String? triage; // fix-now | out-of-scope | false-positive
  String? triageReason;
  String? sameAs;
  final List<int> seenInRounds;
  String? followUp;
  Finding({required this.fingerprint, required this.source, required this.severity, required this.summary,
      this.file, this.triage, this.triageReason, this.sameAs, List<int>? seenInRounds, this.followUp})
      : seenInRounds = seenInRounds ?? [];

  Map<String, Object?> toJson() => {
        'fingerprint': fingerprint, 'source': source, 'severity': severity, 'summary': summary,
        'file': file, 'triage': triage, 'triageReason': triageReason, 'sameAs': sameAs,
        'seenInRounds': seenInRounds, 'followUp': followUp,
      };
  factory Finding.fromJson(Map j) => Finding(
      fingerprint: j['fingerprint'], source: j['source'], severity: j['severity'], summary: j['summary'],
      file: j['file'], triage: j['triage'], triageReason: j['triageReason'], sameAs: j['sameAs'],
      seenInRounds: [...(j['seenInRounds'] as List? ?? const []).cast<int>()], followUp: j['followUp']);
}

class FixLoop {
  int round;
  final List<Finding> findings;
  FixLoop({this.round = 0, List<Finding>? findings}) : findings = findings ?? [];
  Map<String, Object?> toJson() => {'round': round, 'findings': [...findings.map((f) => f.toJson())]};
  factory FixLoop.fromJson(Map j) => FixLoop(
      round: j['round'] ?? 0, findings: [...(j['findings'] as List? ?? const []).map((f) => Finding.fromJson(f))]);
}

/// `feature`: an idea from the issue form, starts at the research stage.
/// `fix`: the run that fixes a failed post-merge dev run (research R18); it
/// starts at the code stage and is exempt from being held by its own
/// main-regression issue (see `run_io.dart#heldBy`, `next.dart#decideNext`).
/// `bug`: an ordinary bug report, triaged by the `bug-triage` skill and
/// approved by the maintainer swapping a label (`labels.dart#bugApprovedLabel`)
/// instead of going through Gates 1/2 — it also starts at the code stage
/// (no spec needed, the triage comment already has the root cause) but,
/// unlike `fix`, IS held like a normal feature when main has a known
/// regression, since it isn't the run fixing that regression.
enum RunKind { feature, fix, bug }

class SuiteResult {
  final String suite;
  final bool passed;
  final int durationMs;
  final String? failure;
  final String? url; // the API it ran against; null in records from before issue #156
  SuiteResult(this.suite, {required this.passed, required this.durationMs, this.failure, this.url});

  Map<String, Object?> toJson() =>
      {'suite': suite, 'passed': passed, 'durationMs': durationMs, 'failure': failure, 'url': url};
  factory SuiteResult.fromJson(Map j) => SuiteResult(j['suite'],
      passed: j['passed'], durationMs: j['durationMs'], failure: j['failure'], url: j['url']);
}

/// One full run of every device suite at one commit against one API (research R17).
class RegressionRun {
  final String target; // pre-merge | dev
  final String sha;
  final String url;
  final int? build;
  final List<String> suites;
  final Map<String, SuiteResult> results;
  final DateTime startedAt;
  RegressionRun({required this.target, required this.sha, required this.url, this.build, required this.suites,
      Map<String, SuiteResult>? results, required this.startedAt})
      : results = results ?? {};

  void record(SuiteResult r) => results[r.suite] = r;

  List<String> get remaining => [for (final s in suites) if (!results.containsKey(s)) s];
  List<SuiteResult> get failed => [for (final s in suites) if (results[s]?.passed == false) results[s]!];
  int get totalMs => results.values.fold(0, (a, r) => a + r.durationMs);

  /// `pass` only when every suite ran and passed; no suites at all is a `fail`.
  String get result {
    if (suites.isEmpty || failed.isNotEmpty) return 'fail';
    return remaining.isEmpty ? 'pass' : 'incomplete';
  }

  Map<String, Object?> toJson() => {
        'target': target, 'sha': sha, 'url': url, 'build': build, 'suites': suites,
        'results': [for (final s in suites) if (results[s] != null) results[s]!.toJson()],
        'startedAt': _iso(startedAt),
      };
  factory RegressionRun.fromJson(Map j) => RegressionRun(
      target: j['target'], sha: j['sha'], url: j['url'], build: j['build'],
      suites: [...(j['suites'] as List).cast<String>()],
      results: {for (final r in (j['results'] as List? ?? const [])) (r as Map)['suite'] as String: SuiteResult.fromJson(r)},
      startedAt: _date(j['startedAt'])!);
}

/// Stage 7 bookkeeping: the dev build that contains this feature's merge.
class DevRun {
  String? mergeSha;
  int? build;
  String? sha;
  String? runUrl;
  String result; // pending | pass | fail | none (docs-only merge, no dev build)
  bool handedOff;
  DevRun({this.mergeSha, this.build, this.sha, this.runUrl, this.result = 'pending', this.handedOff = false});

  Map<String, Object?> toJson() => {
        'mergeSha': mergeSha, 'build': build, 'sha': sha, 'runUrl': runUrl, 'result': result, 'handedOff': handedOff,
      };
  factory DevRun.fromJson(Map j) => DevRun(
      mergeSha: j['mergeSha'], build: j['build'], sha: j['sha'], runUrl: j['runUrl'],
      result: j['result'] ?? 'pending', handedOff: j['handedOff'] ?? false);
}

class Event {
  final DateTime at;
  final Stage stage;
  final String kind; // started | step | gate | finding | blocked | unblocked | done | qa
  final String text;
  final String? details;
  Event({required this.at, required this.stage, required this.kind, required this.text, this.details});

  Map<String, Object?> toJson() =>
      {'at': _iso(at), 'stage': stage.name, 'kind': kind, 'text': text, 'details': details};
  factory Event.fromJson(Map j) => Event(
      at: _date(j['at'])!, stage: Stage.values.byName(j['stage']), kind: j['kind'], text: j['text'],
      details: j['details']);
}

/// One issue's journey through the factory. Persisted as PIPELINE.state.json.
class FeatureRun {
  static const schema = 1;

  final int issue;
  final String slug;
  final String specDir;
  final String branch;
  final String worktree;
  final RunKind kind;

  /// Further approved bugs fixed on this same branch (a `bug` run only): the run is keyed by
  /// [issue], the first bug, and every bug in [batch] is fixed on [branch], shares one
  /// regression run and one PR, and is closed by that PR's `Fixes #N` lines.
  final List<int> batch;
  Stage stage;
  RunState _state;
  Blocked? _blocked;
  final List<GateDecision> gates;
  final FixLoop fixLoop;
  int? statusCommentId;
  int? prNumber;
  bool? backendChanged;
  bool? infraChanged;
  RegressionRun? regression;
  DevRun? devRun;
  final List<Event> _timeline;

  FeatureRun({
    required this.issue,
    required this.slug,
    required this.specDir,
    required this.branch,
    required this.worktree,
    this.kind = RunKind.feature,
    List<int>? batch,
    this.stage = Stage.research,
    RunState state = RunState.running,
    Blocked? blocked,
    List<GateDecision>? gates,
    FixLoop? fixLoop,
    this.statusCommentId,
    this.prNumber,
    this.backendChanged,
    this.infraChanged,
    this.regression,
    this.devRun,
    List<Event>? timeline,
  })  : batch = batch ?? [],
        _state = state,
        _blocked = blocked,
        gates = gates ?? [],
        fixLoop = fixLoop ?? FixLoop(),
        _timeline = timeline ?? [];

  /// The run's own issue plus every bug batched onto it.
  List<int> get allIssues => [issue, ...batch];

  RunState get state => _state;
  Blocked? get blocked => _blocked;
  List<Event> get timeline => List.unmodifiable(_timeline);

  void addEvent(Event e) => _timeline.add(e);

  void transition(RunState to) {
    if (!_allowed[_state]!.contains(to)) throw InvalidTransition(_state, to);
    _state = to;
    if (to != RunState.blocked) _blocked = null;
  }

  void block(Blocked b) {
    transition(RunState.blocked);
    _blocked = b;
  }

  void unblock() => transition(RunState.running);

  /// Test-only: put the run in any state regardless of rules.
  void forceState(RunState s) => _state = s;

  Map<String, Object?> toJson() => {
        'schema': schema,
        'issue': issue,
        'slug': slug,
        'specDir': specDir,
        'branch': branch,
        'worktree': worktree,
        'kind': kind.name,
        'batch': batch,
        'stage': stage.name,
        'state': _state.json,
        'blocked': _blocked?.toJson(),
        'gates': [...gates.map((g) => g.toJson())],
        'fixLoop': fixLoop.toJson(),
        'statusCommentId': statusCommentId,
        'prNumber': prNumber,
        'backendChanged': backendChanged,
        'infraChanged': infraChanged,
        'regression': regression?.toJson(),
        'devRun': devRun?.toJson(),
        'timeline': [..._timeline.map((e) => e.toJson())],
      };

  factory FeatureRun.fromJson(Map j) => FeatureRun(
        issue: j['issue'],
        slug: j['slug'],
        specDir: j['specDir'],
        branch: j['branch'],
        worktree: j['worktree'],
        kind: j['kind'] == null ? RunKind.feature : RunKind.values.byName(j['kind']),
        batch: [...(j['batch'] as List? ?? const []).cast<int>()],
        stage: Stage.values.byName(j['stage']),
        state: RunState.parse(j['state']),
        blocked: j['blocked'] == null ? null : Blocked.fromJson(j['blocked']),
        gates: [...(j['gates'] as List? ?? const []).map((g) => GateDecision.fromJson(g))],
        fixLoop: j['fixLoop'] == null ? null : FixLoop.fromJson(j['fixLoop']),
        statusCommentId: j['statusCommentId'],
        prNumber: j['prNumber'],
        backendChanged: j['backendChanged'],
        infraChanged: j['infraChanged'],
        regression: j['regression'] == null ? null : RegressionRun.fromJson(j['regression']),
        devRun: j['devRun'] == null ? null : DevRun.fromJson(j['devRun']),
        timeline: [...(j['timeline'] as List? ?? const []).map((e) => Event.fromJson(e))],
      );
}

class RunStateStore {
  static const fileName = 'PIPELINE.state.json';

  static FeatureRun? load(String specDir) {
    final f = File('$specDir/$fileName');
    if (!f.existsSync()) return null;
    return FeatureRun.fromJson(jsonDecode(f.readAsStringSync()) as Map);
  }

  static void save(String specDir, FeatureRun run) {
    File('$specDir/$fileName')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(run.toJson())}\n');
  }
}
