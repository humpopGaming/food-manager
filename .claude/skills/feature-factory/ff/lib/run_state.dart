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
  final String severity;
  final String summary;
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

class Release {
  String bump;
  final List<int> batchedIssues;
  String prodDeploy; // not-needed | awaiting | confirmed
  String? mainSha;
  String? version;
  String? releaseRunUrl;
  String? releaseUrl;
  Release({this.bump = 'patch', List<int>? batchedIssues, this.prodDeploy = 'not-needed', this.mainSha,
      this.version, this.releaseRunUrl, this.releaseUrl})
      : batchedIssues = batchedIssues ?? [];

  Map<String, Object?> toJson() => {
        'bump': bump, 'batchedIssues': batchedIssues, 'prodDeploy': prodDeploy, 'mainSha': mainSha,
        'version': version, 'releaseRunUrl': releaseRunUrl, 'releaseUrl': releaseUrl,
      };
  factory Release.fromJson(Map j) => Release(
      bump: j['bump'], batchedIssues: [...(j['batchedIssues'] as List? ?? const []).cast<int>()],
      prodDeploy: j['prodDeploy'], mainSha: j['mainSha'], version: j['version'],
      releaseRunUrl: j['releaseRunUrl'], releaseUrl: j['releaseUrl']);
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
  Stage stage;
  RunState _state;
  Blocked? _blocked;
  final List<GateDecision> gates;
  final FixLoop fixLoop;
  int? statusCommentId;
  int? prNumber;
  bool? backendChanged;
  Release? release;
  final List<Event> _timeline;

  FeatureRun({
    required this.issue,
    required this.slug,
    required this.specDir,
    required this.branch,
    required this.worktree,
    this.stage = Stage.research,
    RunState state = RunState.running,
    Blocked? blocked,
    List<GateDecision>? gates,
    FixLoop? fixLoop,
    this.statusCommentId,
    this.prNumber,
    this.backendChanged,
    this.release,
    List<Event>? timeline,
  })  : _state = state,
        _blocked = blocked,
        gates = gates ?? [],
        fixLoop = fixLoop ?? FixLoop(),
        _timeline = timeline ?? [];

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
        'stage': stage.name,
        'state': _state.json,
        'blocked': _blocked?.toJson(),
        'gates': [...gates.map((g) => g.toJson())],
        'fixLoop': fixLoop.toJson(),
        'statusCommentId': statusCommentId,
        'prNumber': prNumber,
        'backendChanged': backendChanged,
        'release': release?.toJson(),
        'timeline': [..._timeline.map((e) => e.toJson())],
      };

  factory FeatureRun.fromJson(Map j) => FeatureRun(
        issue: j['issue'],
        slug: j['slug'],
        specDir: j['specDir'],
        branch: j['branch'],
        worktree: j['worktree'],
        stage: Stage.values.byName(j['stage']),
        state: RunState.parse(j['state']),
        blocked: j['blocked'] == null ? null : Blocked.fromJson(j['blocked']),
        gates: [...(j['gates'] as List? ?? const []).map((g) => GateDecision.fromJson(g))],
        fixLoop: j['fixLoop'] == null ? null : FixLoop.fromJson(j['fixLoop']),
        statusCommentId: j['statusCommentId'],
        prNumber: j['prNumber'],
        backendChanged: j['backendChanged'],
        release: j['release'] == null ? null : Release.fromJson(j['release']),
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
