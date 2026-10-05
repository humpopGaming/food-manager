import 'dart:io';

import 'package:args/args.dart';

import 'begin.dart';
import 'cli.dart';
import 'config.dart';
import 'doctor.dart';
import 'flaky.dart';
import 'gates.dart';
import 'git.dart';
import 'github.dart';
import 'locks.dart';
import 'main_health.dart';
import 'next.dart';
import 'pipeline_md.dart';
import 'run_io.dart';
import 'run_state.dart';
import 'setup.dart';
import 'stage_commands.dart';

/// `<skill>/templates`, found relative to `<skill>/ff/bin/ff.dart`.
String templatesDir() => '${File.fromUri(Platform.script).parent.parent.parent.path}/templates';

typedef GitHubFactory = GitHub Function(CliContext ctx);

GitHub _defaultGitHub(CliContext ctx) => GhCliGitHub(ctx.proc, repoRoot: ctx.repoRoot, dryRun: ctx.dryRun);

/// Loads the config or stops with exit 3.
FactoryConfig requireConfig(CliContext ctx) {
  final r = FactoryConfig.load(ctx.repoRoot);
  if (!r.ok) throw ConfigProblems(r.problems);
  return r.config!;
}

String reqArg(ArgResults a, String name) {
  final v = a[name] as String?;
  if (v == null || v.isEmpty) throw UsageError('--$name is required');
  return v;
}

String? detailsFrom(ArgResults a) {
  final f = a['details-file'] as String?;
  return f == null ? null : File(f).readAsStringSync();
}

Stage stageArg(ArgResults a) {
  final s = reqArg(a, 'stage');
  return Stage.values.where((v) => v.name == s).firstOrNull ??
      (throw UsageError('unknown stage "$s" — one of ${Stage.values.map((v) => v.name).join(', ')}'));
}

LockKind _kind(ArgResults a) => reqArg(a, 'kind') == 'device' ? LockKind.device : LockKind.run;

final ffCommands = buildCommands();

Map<String, Command> buildCommands({GitHubFactory github = _defaultGitHub}) {
  RunIO io(CliContext ctx) => RunIO.load(ctx, github: github(ctx));

  return {
    ...buildStageCommands(io),
    'doctor': Command('Validate config, tools, auth and labels', (ctx, args) async {
      final config = requireConfig(ctx);
      final report = await Doctor(ctx.repoRoot, config, ctx.proc).run();
      if (!report.ok) throw ConfigProblems(report.problems);
      return CliResult.ok(report.toJson());
    }),
    'setup': Command('Draft the config; with --write, write it plus the issue form and labels',
        (ctx, args) async {
      // The main checkout's folder names the repo, even when run from a worktree.
      final common = await Git(ctx.proc, ctx.repoRoot).commonDir();
      final segments = common.split('/').where((s) => s.isNotEmpty).toList();
      final r = await runSetup(
        repoRoot: ctx.repoRoot,
        templatesDir: templatesDir(),
        github: github(ctx),
        write: args['write'] as bool,
        repoName: segments.length >= 2 ? segments[segments.length - 2] : null,
      );
      return CliResult.ok(r.toJson());
    }, configure: (p) => p.addFlag('write', negatable: false)),
    'begin': Command(
        'Stage 1 start (or, with --fix, a main-regression fix run; or, with --bug, an '
        'approved bug-triage run): worktree, branch, spec folder, state', (ctx, args) async {
      final x = io(ctx);
      final issue = await x.gh.issue(intIssue(args));
      final fix = args['fix'] as bool;
      final bug = args['bug'] as bool;
      if (fix && bug) throw UsageError('--fix and --bug are mutually exclusive');
      final kind = fix ? RunKind.fix : (bug ? RunKind.bug : RunKind.feature);
      final BeginResult r;
      try {
        r = await beginRun(
          repoRoot: ctx.repoRoot,
          config: x.config,
          git: Git(ctx.proc, ctx.repoRoot),
          issue: issue,
          repoUrl: (await x.repo()).url,
          clock: ctx.clock,
          kind: kind,
        );
      } on ArgumentError catch (e) {
        throw UsageError('${e.message}');
      }
      if (r.created) await x.persist(r.run);
      return CliResult.ok({...r.toJson(), 'kind': r.run.kind.name, 'stage': r.run.stage.name});
    }, configure: (p) => p
      ..addFlag('fix', negatable: false)
      ..addFlag('bug', negatable: false)),
    'batch-queue': Command('List approved bugs no run owns yet (the batch queue)', (ctx, args) async {
      final x = io(ctx);
      final queue = await batchQueue(gh: x.gh, runs: allRuns(ctx.repoRoot, x.config));
      return CliResult.ok({'queue': [for (final i in queue) {'issue': i.number, 'title': i.title}]});
    }),
    'batch-add': Command('Put another approved bug (--add N) on this bug run branch', (ctx, args) async {
      final x = io(ctx);
      final run = x.requireRun(intIssue(args));
      final n = int.tryParse('${args['add'] ?? ''}') ?? (throw UsageError('--add <issue> is required'));
      try {
        addToBatch(run: run, issue: await x.gh.issue(n), runs: allRuns(ctx.repoRoot, x.config));
      } on ArgumentError catch (e) {
        throw UsageError('${e.message}');
      }
      run.addEvent(x.event(run.stage, 'step', 'Batched bug #$n onto this branch'));
      await x.persist(run);
      return CliResult.ok({'batch': run.allIssues});
    }, configure: (p) => p.addOption('add')),
    'flaky': Command('File (or add an occurrence to) the issue for a test that failed then passed on re-run',
        (ctx, args) async {
      final x = io(ctx);
      final r = await reportFlaky(
          gh: x.gh,
          suite: reqArg(args, 'suite'),
          test: reqArg(args, 'test'),
          details: File(reqArg(args, 'details-file')).readAsStringSync());
      return CliResult.ok(r.toJson());
    }, configure: (p) => p
      ..addOption('suite')
      ..addOption('test')
      ..addOption('details-file')),
    'next': Command('Decide what to do now; records a gate /go or /revise before returning', (ctx, args) async {
      final n = intIssue(args);
      final loaded = FactoryConfig.load(ctx.repoRoot);
      if (loaded.problems.any((p) => p.key == 'config')) {
        return CliResult.ok(NextAction('setup-needed', reason: loaded.problems.first.toString()).toJson());
      }
      return CliResult.ok(await runNext(io(ctx), n));
    }),
    'gate': Command('Read the gate decision (no changes)', (ctx, args) async {
      final x = io(ctx);
      final run = x.requireRun(intIssue(args));
      final issue = await x.gh.issue(run.issue);
      return CliResult.ok(readGate(
        comments: issue.comments,
        since: _gateSince(run),
        approvers: await x.approvers(),
        actedOn: {for (final g in run.gates) g.commentId},
      ).toJson());
    }),
    'stage-done': Command('Mark the current stage complete', (ctx, args) async {
      final x = io(ctx);
      final run = x.requireRun(intIssue(args));
      final stage = stageArg(args);
      if (run.stage != stage) {
        throw UsageError('current stage is ${run.stage.name}, not ${stage.name}');
      }
      final pr = int.tryParse('${args['pr'] ?? ''}');
      if (stage == Stage.pr && pr == null) throw UsageError('stage-done --stage pr needs --pr <number>');
      if (stage == Stage.code && run.kind == RunKind.feature) {
        final suite = featureSuite(x.config, run);
        if (!File('${flutterDirOf(x.config, run)}/$suite').existsSync()) {
          throw FfBlocked(await blockRun(x, run, 'feature-suite-missing',
              'the code stage must add the feature\'s own device suite $suite, which joins the regression suite',
              're-run the code stage: /feature-factory ${run.issue} --stage code'));
        }
      }
      if (stage == Stage.pr) await requireRegressionPass(x, run);
      if (stage == Stage.release) {
        await requireHandoff(x, run);
        run.devRun?.handedOff = true;
      }
      run.addEvent(x.event(stage, 'done', '${stage.name} complete'));
      switch (stage) {
        case Stage.research:
        case Stage.spec:
          run.transition(RunState.waitingGate);
        case Stage.pr:
          run
            ..prNumber = pr
            ..transition(RunState.waitingMerge);
        case Stage.release:
          run.transition(RunState.released);
        case Stage.code:
        case Stage.verify:
        case Stage.review:
        case Stage.fix:
          run.stage = Stage.values[stage.index + 1];
      }
      await x.persist(run);
      if (stage == Stage.release) {
        for (final n in run.allIssues) {
          if ((await x.gh.issue(n)).open) await x.gh.closeIssue(n);
        }
      }
      return CliResult.ok({'stage': run.stage.name, 'state': run.state.json});
    }, configure: (p) => p
      ..addOption('stage')
      ..addOption('pr')),
    'event': Command('Append a timeline event', (ctx, args) async {
      final x = io(ctx);
      final run = x.requireRun(intIssue(args));
      run.addEvent(x.event(stageArg(args), reqArg(args, 'kind'), reqArg(args, 'text'), details: detailsFrom(args)));
      await x.persist(run);
      return CliResult.ok({});
    }, configure: (p) => p
      ..addOption('stage')
      ..addOption('kind')
      ..addOption('text')
      ..addOption('details-file')),
    'block': Command('Stop the run with a reason and the next action', (ctx, args) async {
      final x = io(ctx);
      final run = x.requireRun(intIssue(args));
      final b = await blockRun(x, run, reqArg(args, 'code'), reqArg(args, 'reason'), reqArg(args, 'next'),
          details: detailsFrom(args));
      throw FfBlocked(b);
    }, configure: (p) => p
      ..addOption('code')
      ..addOption('reason')
      ..addOption('next')
      ..addOption('details-file')),
    'unblock': Command('Clear a block and continue', (ctx, args) async {
      final x = io(ctx);
      final run = x.requireRun(intIssue(args));
      if (run.state == RunState.blocked) {
        run
          ..unblock()
          ..addEvent(x.event(run.stage, 'unblocked', 'Block cleared'));
        await x.persist(run);
      }
      return CliResult.ok({'state': run.state.json});
    }),
    'comment': Command('Post or edit the marked comment of a kind', (ctx, args) async {
      final x = io(ctx);
      final run = x.requireRun(intIssue(args));
      final onPr = args['on-pr'] as bool;
      if (onPr && run.prNumber == null) throw UsageError('--on-pr but the run has no PR yet');
      final target = onPr ? run.prNumber! : run.issue;
      final id = await x.gh.upsertMarkedComment(
          target, reqArg(args, 'kind'), File(reqArg(args, 'body-file')).readAsStringSync());
      return CliResult.ok({'commentId': id, 'target': target});
    }, configure: (p) => p
      ..addOption('kind')
      ..addOption('body-file')
      ..addFlag('on-pr', negatable: false)),
    'commit-log': Command('Commit the feature folder and push the branch', (ctx, args) async {
      final x = io(ctx);
      final run = x.requireRun(intIssue(args));
      if (ctx.dryRun) return CliResult.ok({'sha': null, 'plannedWrites': ['commit+push ${run.branch}']});
      final git = Git(ctx.proc, run.worktree);
      final sha = await git.commitPaths([run.specDir], reqArg(args, 'message'));
      await git.push(run.branch);
      return CliResult.ok({'sha': sha});
    }, configure: (p) => p.addOption('message', abbr: 'm')),
    'drop': Command('Close the issue, record why, remove the worktree and branch', (ctx, args) async {
      final x = io(ctx);
      final run = x.requireRun(intIssue(args));
      final reason = reqArg(args, 'reason');
      run
        ..addEvent(x.event(run.stage, 'done', 'Dropped: $reason'))
        ..transition(RunState.dropped);
      await x.persist(run);
      await x.gh.upsertMarkedComment(run.issue, 'status',
          '${renderStatusComment(run, await x.view(run))}\n**Dropped:** $reason\n');
      await x.gh.closeIssue(run.issue);
      if (!ctx.dryRun) {
        final git = Git(ctx.proc, ctx.repoRoot);
        await git.removeWorktree(run.worktree);
        try {
          await git.deleteBranch(run.branch);
        } on GitException {
          // Never pushed, or already gone on the remote: nothing to clean up.
        }
      }
      return CliResult.ok({'dropped': run.issue, 'reason': reason});
    }, configure: (p) => p.addOption('reason')),
    'lock': Command('lock acquire|release|show --kind device|run', (ctx, args) async {
      final x = io(ctx);
      final n = intIssue(args);
      final kind = _kind(args);
      final locks = await x.locks();
      final op = args.rest.isEmpty ? 'show' : args.rest.first;
      switch (op) {
        case 'acquire':
          final r = locks.acquire(kind, issue: n, sessionId: ctx.sessionId);
          if (!r.acquired && kind == LockKind.device) {
            final h = r.holder!;
            final run = x.requireRun(n);
            final b = await blockRun(x, run, 'lock-held',
                'the device-test lock is held by #${h.issue} (${lockText(h)})',
                h.stale
                    ? 'the holder looks stale — if that session is gone, run /feature-factory unlock'
                    : 'wait for #${h.issue} to finish its device tests, then /feature-factory $n');
            throw FfBlocked(b);
          }
          return CliResult.ok(r.toJson());
        case 'take-over':
          // Only after the maintainer confirmed the holding session is gone.
          final replaced = locks.forceBreak(kind, issue: n);
          return CliResult.ok({
            ...locks.acquire(kind, issue: n, sessionId: ctx.sessionId).toJson(),
            'replaced': replaced?.toJson(),
          });
        case 'release':
          return CliResult.ok({'released': locks.release(kind, issue: n, sessionId: ctx.sessionId)});
        case 'show':
          return CliResult.ok({'holder': locks.show(kind, issue: n)?.toJson()});
        default:
          throw UsageError('lock needs acquire, take-over, release or show');
      }
    }, configure: (p) => p.addOption('kind')),
  };
}

DateTime _gateSince(FeatureRun run) =>
    run.timeline.lastWhere((e) => e.kind == 'done', orElse: () => run.timeline.last).at;

/// Records a block: timeline event (with details), state, labels, comment.
Future<Blocked> blockRun(RunIO x, FeatureRun run, String code, String reason, String next,
    {String? details}) async {
  final ev = x.event(run.stage, 'blocked', reason, details: details);
  run.addEvent(ev);
  final b = Blocked(code: code, reason: reason, nextAction: next, detailRef: '#${anchorFor(ev)}', since: ev.at);
  if (run.state == RunState.blocked) run.unblock();
  if (run.state != RunState.running) run.transition(RunState.running);
  run.block(b);
  await x.persist(run);
  return b;
}

const _gateNumber = {Stage.research: 1, Stage.spec: 2};

/// I/O around [decideNext]: gathers inputs, applies a gate decision, persists.
Future<Map<String, Object?>> runNext(RunIO io, int n) async {
  final issue = await io.gh.issue(n);
  final run = findRun(io.ctx.repoRoot, io.config, n);
  final runLock = (await io.locks()).show(LockKind.run, issue: n);
  final other = runLock != null && runLock.sessionId != io.ctx.sessionId ? runLock : null;

  GateRead? gate;
  PullRequest? pr;
  if (run != null && run.state == RunState.waitingGate) {
    gate = readGate(
      comments: issue.comments,
      since: _gateSince(run),
      approvers: await io.approvers(),
      actedOn: {for (final g in run.gates) g.commentId},
    );
  }
  if (run != null && run.state == RunState.waitingMerge && run.prNumber != null) {
    pr = await io.gh.pr(run.prNumber!);
  }
  final needsHealth = run != null && (run.state == RunState.waitingMerge || run.stage == Stage.release);
  final red = needsHealth ? await MainHealth(io.gh).get() : null;

  final action = decideNext(NextInput(
      configOk: true, run: run, issue: issue, gate: gate, otherSession: other, pr: pr, mainRegression: red));

  if (action.applyGate && run != null && gate?.comment != null) {
    final c = gate!.comment!;
    run.gates.add(GateDecision(
      gate: _gateNumber[run.stage] ?? 0,
      command: gate.decision,
      notes: gate.notes,
      author: c.author,
      commentUrl: c.url,
      commentId: c.id,
      at: io.ctx.clock.now(),
    ));
    run
      ..transition(RunState.running)
      ..addEvent(io.event(run.stage, 'gate', '/${gate.decision} by @${c.author}'
          '${gate.notes.isEmpty ? '' : ': ${gate.notes}'}'))
      ..stage = action.stage!;
    await io.persist(run);
  }
  // The status comment must say "held", not "merge it", while main is red.
  if (action.action == 'held' && run != null) await io.persist(run);
  // decideNext's 'release' action is advisory only (NextAction.stage is just a JSON field,
  // like every other action) — nothing else ever actually moves `run.stage` from `pr` to
  // `release` once the PR merges. Found live 2026-10-03: `dev-run` refused every call with
  // "dev-run is for a merged feature at the release stage" because `run.stage` was still
  // `pr`, even though the PR had been merged for hours. The dedicated test fixtures for
  // `dev-run`/`release-check` hand-set `run.stage = Stage.release` directly, which is why
  // this gap was never exercised. `waitingMerge -> running` is an allowed transition
  // (run_state.dart's `_allowed` map), same as the gate-driven one above.
  if (action.action == 'release' && run != null && run.stage != Stage.release) {
    run
      ..transition(RunState.running)
      ..addEvent(io.event(run.stage, 'step', 'PR #${run.prNumber} merged — entering release'))
      ..stage = Stage.release;
    await io.persist(run);
  }

  final resume = <String, Object?>{};
  if (run != null && action.action == 'run-stage') {
    if (action.stage == Stage.spec) {
      resume['qa'] = [for (final e in run.timeline) if (e.kind == 'qa') e.text];
    }
    final tasks = File('${specDirOf(run)}/tasks.md');
    if (action.stage == Stage.code && tasks.existsSync()) {
      resume['resumeTask'] = firstOpenTask(tasks.readAsStringSync());
    }
  }
  return {
    ...action.toJson(),
    ...resume,
    if (run != null)
      'run': {
        'branch': run.branch,
        'worktree': run.worktree,
        'specDir': run.specDir,
        'kind': run.kind.name,
        'featureSuite': featureSuite(io.config, run),
      },
    if (red != null) 'mainRegression': {'issue': red.number, 'title': red.title},
    'issueTitle': issue.title,
  };
}
