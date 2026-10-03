import 'gates.dart';
import 'github.dart';
import 'locks.dart';
import 'run_state.dart';

class NextInput {
  final bool configOk;
  final FeatureRun? run;
  final Issue issue;
  final GateRead? gate;
  final LockInfo? otherSession;
  final PullRequest? pr;

  /// The open `factory:main-regression` issue, if `main` is known to fail on dev.
  final IssueSummary? mainRegression;
  NextInput({required this.configOk, this.run, required this.issue, this.gate, this.otherSession, this.pr,
      this.mainRegression});
}

/// The id of the first `- [ ] T…` line in a tasks.md, where the code stage resumes.
String? firstOpenTask(String tasksMd) =>
    RegExp(r'^\s*-\s\[ \]\s+(T\d+[a-z]?)\b', multiLine: true).firstMatch(tasksMd)?.group(1);

class NextAction {
  /// setup-needed | begin | run-stage | wait-gate | revise-stage | drop |
  /// wait-merge | held | release | blocked | done | held-by-other-session
  final String action;
  final Stage? stage;
  final String reason;
  final String notes;

  /// True when a gate `/go` must be recorded before running [stage].
  final bool applyGate;
  NextAction(this.action, {this.stage, this.reason = '', this.notes = '', this.applyGate = false});

  Map<String, Object?> toJson() =>
      {'action': action, 'stage': stage?.name, 'reason': reason, 'notes': notes, 'applyGate': applyGate};
}

const _afterGate = {Stage.research: Stage.spec, Stage.spec: Stage.code};

/// The single decision the skill's loop asks for (contracts/ff-cli.md).
/// Pure: all reads happen before, all writes after.
NextAction decideNext(NextInput i) {
  if (!i.configOk) return NextAction('setup-needed', reason: 'no .claude/feature-factory.yml yet');
  final other = i.otherSession;
  if (other != null) {
    return NextAction('held-by-other-session',
        reason: 'issue #${i.issue.number} is being driven by session ${other.sessionId} '
            'since ${other.since.toUtc().toIso8601String()}${other.stale ? ' (stale)' : ''}');
  }
  final r = i.run;
  if (r == null) {
    return i.issue.open
        ? NextAction('begin', stage: Stage.research, reason: 'new idea')
        : NextAction('done', reason: 'issue #${i.issue.number} is closed');
  }
  final red = r.kind == RunKind.fix ? null : i.mainRegression;
  switch (r.state) {
    case RunState.released:
    case RunState.dropped:
      return NextAction('done', reason: 'feature is ${r.state.json}');
    case RunState.blocked:
      return NextAction('blocked', stage: r.stage, reason: r.blocked!.reason, notes: r.blocked!.nextAction);
    case RunState.running:
      if (r.stage == Stage.release && r.devRun?.result == 'fail' && red != null) {
        return NextAction('held', stage: r.stage,
            reason: 'dev build ${r.devRun!.build} failed the device suites; waiting for the fix tracked in '
                '#${red.number}',
            notes: 'run /feature-factory ${red.number} to drive the fix, then /feature-factory ${i.issue.number}');
      }
      return NextAction('run-stage', stage: r.stage, reason: 'continuing ${r.stage.name}');
    case RunState.waitingMerge:
      final pr = i.pr;
      if (pr != null && pr.merged) return NextAction('release', stage: Stage.release, reason: 'PR #${pr.number} merged');
      if (pr != null && pr.closedUnmerged) {
        return NextAction('drop', reason: 'PR #${pr.number} was closed without merging — give a reason to record');
      }
      if (red != null) {
        return NextAction('held', stage: r.stage,
            reason: 'main has a known regression (#${red.number}), so every feature is held at Gate 3 — '
                'do not merge PR #${r.prNumber} yet',
            notes: 'run /feature-factory ${red.number} to drive the fix, then /feature-factory ${i.issue.number}');
      }
      return NextAction('wait-merge', stage: r.stage, reason: 'waiting for you to merge PR #${r.prNumber}');
    case RunState.waitingGate:
      final g = i.gate;
      switch (g?.decision) {
        case 'go':
          return NextAction('run-stage', stage: _afterGate[r.stage], reason: '/go', notes: g!.notes, applyGate: true);
        case 'revise':
          return NextAction('revise-stage', stage: r.stage, reason: '/revise', notes: g!.notes, applyGate: true);
        case 'drop':
          return NextAction('drop', stage: r.stage, reason: '/drop', notes: g!.notes);
        default:
          final extra = [
            ...?g?.rejected,
            for (final c in g?.ignored ?? const <IssueComment>[]) 'ignored a command from @${c.author} (not an approver)',
          ];
          return NextAction('wait-gate', stage: r.stage,
              reason: 'waiting for /go, /revise or /drop on issue #${i.issue.number}'
                  '${extra.isEmpty ? '' : ' — ${extra.join('; ')}'}');
      }
  }
}
