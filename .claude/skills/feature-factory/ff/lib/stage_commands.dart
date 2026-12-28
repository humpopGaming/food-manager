import 'dart:convert';
import 'dart:io';

import 'begin.dart';
import 'changes.dart';
import 'cli.dart';
import 'commands.dart';
import 'config.dart';
import 'dev_runs.dart';
import 'device.dart';
import 'evidence.dart';
import 'fix_loop.dart';
import 'git.dart';
import 'local_api.dart';
import 'locks.dart';
import 'main_health.dart';
import 'regression.dart';
import 'release.dart';
import 'run_io.dart';
import 'run_state.dart';
import 'status.dart';

/// Appends a `Fixes #N` line for every issue in [issues] the body does not already close, so the
/// merge closes them all — the open issue was the bug-factory's "fixed but not closed" symptom.
String withFixesLines(String body, List<int> issues) {
  final missing = [
    for (final n in issues)
      if (!RegExp(r'(?:fixes|closes|resolves)\s+#' '$n' r'\b', caseSensitive: false).hasMatch(body)) n,
  ];
  if (missing.isEmpty) return body;
  return '${body.trimRight()}\n\n${[for (final n in missing) 'Fixes #$n'].join('\n')}\n';
}

String _short(String sha) => sha.length > 7 ? sha.substring(0, 7) : sha;

/// The feature's own device suite, relative to the Flutter dir (FR-017).
String featureSuite(FactoryConfig c, FeatureRun run) =>
    '${c.deviceSuites.replaceAll(RegExp(r'/+$'), '')}/${run.slug.replaceAll('-', '_')}_test.dart';

String flutterDirOf(FactoryConfig c, FeatureRun run) => '${run.worktree}/${c.flutterDir}';

Future<String> commonDirOf(CliContext ctx) => Git(ctx.proc, ctx.repoRoot).commonDir();

Future<LocalApi> localApiOf(RunIO x) async => LocalApi(
    commonDir: await commonDirOf(x.ctx), config: x.config, proc: x.ctx.proc, clock: x.ctx.clock,
    probe: x.ctx.probe, delay: x.ctx.delay);

Future<void> _requireDeviceLock(RunIO x, int n) async {
  final holder = (await x.locks()).show(LockKind.device);
  if (holder?.issue != n) {
    throw UsageError('take the device lock first: ff lock acquire --kind device --issue $n'
        '${holder == null ? '' : ' (held by #${holder.issue})'}');
  }
}

Future<String> _serial(RunIO x, FeatureRun run) async {
  final d = await Device(config: x.config, proc: x.ctx.proc, clock: x.ctx.clock, delay: x.ctx.delay,
          cwd: x.ctx.repoRoot)
      .ensure();
  if (d.serial != null) return d.serial!;
  throw FfBlocked(await blockRun(x, run, 'emulator-failed', d.problem!,
      'start it yourself (emulator -avd ${x.config.avd}) or fix device.avd, then /feature-factory ${run.issue}'));
}

/// Blocks unless the full device suite passed at the worktree's HEAD (FR-016).
Future<void> requireRegressionPass(RunIO x, FeatureRun run) async {
  final git = Git(x.ctx.proc, run.worktree);
  final head = await git.head();
  final reg = run.regression;
  if (reg != null && reg.target == 'pre-merge' && reg.result == 'pass') {
    if (reg.sha == head) return;
    // The run's own bookkeeping (findings, PIPELINE.md, commit-log) commits after the
    // suite ran, so HEAD always moves on. Commits that only touch files the dev workflow
    // ignores (docs, specs/) cannot change what the device suite exercises: still a pass.
    if (await git.isAncestor(reg.sha, head) &&
        docsOnly(await git.changedFilesBetween(reg.sha, head), x.config.devIgnoredPaths)) {
      return;
    }
  }
  final last = reg == null ? 'it has not been run' : 'the last run was ${reg.result} at ${_short(reg.sha)}';
  throw FfBlocked(await blockRun(x, run, 'tests-failing',
      'the full device suite has not passed at ${_short(head)} ($last)',
      'finish the fix loop until ff regression passes at this commit, then /feature-factory ${run.issue}'));
}

/// Blocks unless the Promote to Prod handoff is ready, or there is no dev build at all.
Future<Handoff?> requireHandoff(RunIO x, FeatureRun run) async {
  final d = run.devRun;
  if (d?.result == 'none') return null;
  if (d?.build == null || d?.sha == null) {
    throw FfBlocked(await blockRun(x, run, 'not-ready-for-prod', 'the dev build for this merge has not been found yet',
        'run /feature-factory ${run.issue} to check Deploy to Dev again'));
  }
  final h = await checkHandoff(gh: x.gh, git: Git(x.ctx.proc, run.worktree), config: x.config,
      devRuns: DevRuns(await commonDirOf(x.ctx), x.ctx.clock), build: d!.build!, sha: d.sha!);
  if (h.ready) return h;
  throw FfBlocked(await blockRun(x, run, 'not-ready-for-prod', h.reason, 'run /feature-factory ${run.issue} again'));
}

String _failureText(List<SuiteResult> failed, DevRuns devRuns) => [
      for (final f in failed) ...[
        '${f.suite} — ${_lastPassed(devRuns, f.suite) ?? 'never passed on a dev build here'}',
        f.failure ?? '',
        '',
      ],
    ].join('\n').trim();

String? _lastPassed(DevRuns devRuns, String suite) {
  final l = devRuns.lastPassedOnMain(suite);
  return l == null ? null : 'build ${l.build} (${_short(l.sha)})';
}

Map<String, Command> buildStageCommands(RunIO Function(CliContext) io) => {
      'changed': Command('Diff vs merge-base: backend/infra flags, unit commands, Gate 3 callouts', (ctx, args) async {
        final x = io(ctx);
        final run = x.requireRun(intIssue(args));
        final git = Git(ctx.proc, run.worktree);
        await git.fetch();
        final base = await git.mergeBase('origin/main');
        final c = computeChanges(x.config, await git.changedFiles(base));
        run
          ..backendChanged = c.backendChanged
          ..infraChanged = c.infraChanged;
        await x.persist(run);
        return CliResult.ok({...c.toJson(), 'base': base});
      }),
      'device': Command('Find the running emulator or boot the configured AVD', (ctx, args) async {
        final x = io(ctx);
        return CliResult.ok({'serial': await _serial(x, x.requireRun(intIssue(args)))});
      }),
      'local-api': Command('local-api start|stop|status: the API built from the branch, on this machine',
          (ctx, args) async {
        final x = io(ctx);
        final n = intIssue(args);
        final api = await localApiOf(x);
        final op = args.rest.isEmpty ? 'status' : args.rest.first;
        switch (op) {
          case 'start':
            final run = x.requireRun(n);
            final r = await api.start(
                issue: n, worktree: run.worktree, sha: await Git(ctx.proc, run.worktree).head());
            if (!r.ok) throw FfBlocked(await blockRun(x, run, r.code!, r.problem!, r.next!, details: r.details));
            return CliResult.ok(r.toJson());
          case 'stop':
            return CliResult.ok({'stopped': await api.stop()});
          case 'status':
            final s = api.status();
            return CliResult.ok({'running': s == null ? null : {'issue': s.issue, 'worktree': s.worktree}});
          default:
            throw UsageError('local-api needs start, stop or status');
        }
      }),
      'regression': Command('Run the FULL device suite (pre-merge: local API; dev: the dev build)', (ctx, args) async {
        final x = io(ctx);
        final n = intIssue(args);
        final run = x.requireRun(n);
        final target = reqArg(args, 'target');
        if (target != 'pre-merge' && target != 'dev') throw UsageError('--target must be pre-merge or dev');
        await _requireDeviceLock(x, n);
        final head = await Git(ctx.proc, run.worktree).head();
        late final String url;
        int? build;
        if (target == 'pre-merge') {
          if ((await localApiOf(x)).status()?.issue != n) {
            throw UsageError('start the local API first: ff local-api start --issue $n');
          }
          url = x.config.localApiEmulatorUrl;
        } else {
          final d = run.devRun;
          if (d?.sha == null || d!.sha != head) {
            throw UsageError('check out the dev build first: ff dev-run --issue $n (HEAD is ${_short(head)})');
          }
          url = x.config.devApiBaseUrl;
          build = d.build;
        }
        final runner =
            RegressionRunner(config: x.config, proc: ctx.proc, clock: ctx.clock, flutterDir: flutterDirOf(x.config, run));
        final onLocalApi = [
          if (target == 'dev')
            for (final s in runner.discover()) if (x.config.deviceLocalApiSuites.contains(s)) s.split('/').last,
        ];
        final local = onLocalApi.isEmpty ? null : (await localApiOf(x)).status();
        if (onLocalApi.isNotEmpty && 
            (local?.issue != n || local!.sha != head || !await ctx.probe(x.config.localApiHealthUrl))) {
          throw UsageError('start the local API at the dev build commit first: ff local-api start --issue $n '
              '(device.local_api_suites needs it: ${onLocalApi.join(', ')})');
        }
        final serial = await _serial(x, run);
        var reg = run.regression;
        if ((args['fresh'] as bool) || reg == null || reg.target != target || reg.sha != head || reg.url != url) {
          reg = RegressionRun(target: target, sha: head, url: url, build: build, suites: runner.discover(),
              startedAt: ctx.clock.now());
          run.regression = reg;
        }
        final budget = Duration(minutes: int.tryParse('${args['budget-minutes']}') ?? 8);
        await runner.runAll(reg, serial: serial, budget: budget,
            onSuiteDone: () => RunStateStore.save(specDirOf(run), run));

        final devRuns = DevRuns(await commonDirOf(ctx), ctx.clock);
        final result = reg.result;
        int? red;
        if (result != 'incomplete') {
          final mins = (reg.totalMs / 60000).toStringAsFixed(1);
          run.addEvent(x.event(run.stage, 'step',
              'Full device suite ($target): $result — ${reg.suites.length} suites, $mins min'
              '${onLocalApi.isEmpty ? '' : ' (${onLocalApi.length} against the local API: ${onLocalApi.join(', ')})'}',
              details: reg.failed.isEmpty ? null : _failureText(reg.failed, devRuns)));
          if (target == 'dev') {
            devRuns.record(build: build!, sha: head, passed: result == 'pass', suites: reg.suites, issue: n);
            run.devRun!.result = result;
            final health = MainHealth(x.gh);
            if (result == 'pass') {
              await health.clear(build: build, sha: head);
            } else {
              red = await health.set(
                  build: build, sha: head, failed: reg.failed, runUrl: run.devRun!.runUrl ?? '', foundBy: n);
            }
          }
        }
        await x.persist(run);
        return CliResult.ok({
          'result': result,
          'target': target,
          'sha': head,
          'url': url,
          'build': build,
          'suites': [for (final s in reg.suites) {'suite': s, 'passed': reg.results[s]?.passed, 'url': reg.results[s]?.url}],
          'remaining': reg.remaining,
          'totalMinutes': double.parse((reg.totalMs / 60000).toStringAsFixed(1)),
          'failed': [
            for (final f in reg.failed)
              {'suite': f.suite, 'failure': f.failure, 'lastPassedOnMain': _lastPassed(devRuns, f.suite)},
          ],
          if (red != null) 'mainRegression': {'issue': red},
        });
      }, configure: (p) => p
        ..addOption('target')
        ..addOption('budget-minutes')
        ..addFlag('fresh', negatable: false)),
      'evidence': Command('Screenshots + accessibility dumps of the feature suite in 4 variants', (ctx, args) async {
        final x = io(ctx);
        final n = intIssue(args);
        final run = x.requireRun(n);
        if (run.kind != RunKind.feature) {
          return CliResult.ok({'available': false, 'reason': 'a ${run.kind.name} run has no feature suite to capture'});
        }
        await _requireDeviceLock(x, n);
        if ((await localApiOf(x)).status()?.issue != n) {
          throw UsageError('start the local API first: ff local-api start --issue $n');
        }
        final r = await EvidenceRunner(
                config: x.config, proc: ctx.proc, flutterDir: flutterDirOf(x.config, run),
                outDir: '${specDirOf(run)}/evidence')
            .run(serial: await _serial(x, run), target: featureSuite(x.config, run), url: x.config.localApiEmulatorUrl);
        run.addEvent(x.event(run.stage, 'step',
            r.available ? 'Evidence: ${r.variants.entries.map((e) => '${e.key} ${e.value}').join(', ')}'
                : 'Evidence not available: ${r.reason}',
            details: r.failure));
        await x.persist(run);
        return CliResult.ok(r.toJson());
      }),
      'round': Command('Start the next fix round (stops at fix_loop.cap)', (ctx, args) async {
        final x = io(ctx);
        final run = x.requireRun(intIssue(args));
        final cap = x.config.fixLoopCap;
        if (run.fixLoop.round >= cap) return CliResult.ok({'round': run.fixLoop.round, 'cap': cap, 'capped': true});
        run.fixLoop.round++;
        run.addEvent(x.event(run.stage, 'started', 'Fix round ${run.fixLoop.round} of $cap'));
        await x.persist(run);
        return CliResult.ok({'round': run.fixLoop.round, 'cap': cap, 'capped': false});
      }),
      'findings': Command('Merge one round of triaged findings; apply the stall rule and the cap', (ctx, args) async {
        final x = io(ctx);
        final run = x.requireRun(intIssue(args));
        final items = (jsonDecode(File(reqArg(args, 'add-file')).readAsStringSync()) as List).cast<Map<String, Object?>>();
        final FindingsOutcome o;
        try {
          o = addFindings(run.fixLoop, items, cap: x.config.fixLoopCap, stallRounds: x.config.stallRounds);
        } on FindingsError catch (e) {
          throw UsageError(e.message);
        }
        if (o.stalled.isNotEmpty) {
          final s = o.stalled.first;
          throw FfBlocked(await blockRun(x, run, 'stall',
              'the same finding survived ${s.seenInRounds.length} rounds — ${s.source}: "${s.summary}"',
              'fix it by hand or adjust the spec, then /feature-factory ${run.issue} --stage fix',
              details: [
                for (final f in o.stalled)
                  '${f.source} ${f.severity} ${f.file ?? ''}: ${f.summary} (rounds ${f.seenInRounds.join(', ')})',
              ].join('\n')));
        }
        await x.persist(run);
        return CliResult.ok(o.toJson());
      }, configure: (p) => p.addOption('add-file')),
      'open-pr': Command('Open (or find) the PR and post the Gate 3 summary on it', (ctx, args) async {
        final x = io(ctx);
        final run = x.requireRun(intIssue(args));
        await requireRegressionPass(x, run);
        final body = withFixesLines(File(reqArg(args, 'body-file')).readAsStringSync(), run.allIssues);
        final pr = await x.gh.ensurePr(branch: run.branch, title: reqArg(args, 'title'), body: body);
        run.prNumber = pr;
        await x.gh.upsertMarkedComment(pr, 'gate3', body);
        await x.persist(run);
        return CliResult.ok({'pr': pr});
      }, configure: (p) => p
        ..addOption('title')
        ..addOption('body-file')),
      'dev-run': Command('Find the Deploy to Dev build containing the merge; check out its commit', (ctx, args) async {
        final x = io(ctx);
        final run = x.requireRun(intIssue(args));
        if (run.stage != Stage.release || run.prNumber == null) {
          throw UsageError('dev-run is for a merged feature at the release stage');
        }
        final mergeSha = (await x.gh.pr(run.prNumber!)).mergeSha;
        if (mergeSha == null) throw UsageError('PR #${run.prNumber} is not merged');
        final git = Git(ctx.proc, run.worktree);
        final s = await checkDevRun(gh: x.gh, git: git, config: x.config, mergeSha: mergeSha);
        final d = run.devRun ??= DevRun();
        d.mergeSha = mergeSha;
        var cached = false;
        switch (s.state) {
          case 'failed':
            throw FfBlocked(await blockRun(x, run, 'dev-deploy-failed', s.reason,
                'open ${s.runUrl}, fix what failed (re-run it from Actions, or merge a fix), '
                    'then /feature-factory ${run.issue}'));
          case 'nothing-to-release':
            d.result = 'none';
          case 'ready':
            d
              ..build = s.build
              ..sha = s.sha
              ..runUrl = s.runUrl;
            final known = DevRuns(await commonDirOf(ctx), ctx.clock).forBuild(s.build!);
            cached = known != null && known.sha == s.sha;
            d.result = cached ? (known.passed ? 'pass' : 'fail') : 'pending';
            await git.checkoutDetached(s.sha!);
        }
        run.addEvent(x.event(run.stage, 'step', 'Dev: ${s.reason}${cached ? ' — already tested' : ''}'));
        await x.persist(run);
        return CliResult.ok({...s.toJson(), 'cached': cached, 'result': d.result});
      }),
      'release-check': Command('Is the Promote to Prod handoff ready? (never runs it)', (ctx, args) async {
        final x = io(ctx);
        final run = x.requireRun(intIssue(args));
        final d = run.devRun;
        if (d?.build == null || d?.sha == null) throw UsageError('run ff dev-run first');
        final h = await checkHandoff(gh: x.gh, git: Git(ctx.proc, run.worktree), config: x.config,
            devRuns: DevRuns(await commonDirOf(ctx), ctx.clock), build: d!.build!, sha: d.sha!);
        return CliResult.ok(h.toJson());
      }),
      'main-health': Command('Is main known to fail on dev? (the open factory:main-regression issue)', (ctx, args) async {
        final red = await MainHealth(io(ctx).gh).get();
        return CliResult.ok({'mainRegression': red == null ? null : {'issue': red.number, 'title': red.title}});
      }),
      'status': Command('Every feature in flight, why it stopped, what next; locks and main health', (ctx, args) async {
        final x = io(ctx);
        final open = await x.gh.openIssues();
        final red = await MainHealth(x.gh).get();
        final common = await commonDirOf(ctx);
        final api = LocalApi(commonDir: common, config: x.config, proc: ctx.proc, clock: ctx.clock,
            probe: ctx.probe, delay: ctx.delay);
        return CliResult.ok(buildStatus(
          runs: allRuns(ctx.repoRoot, x.config),
          openIssues: open,
          deviceLock: (await x.locks()).show(LockKind.device),
          mainRegression: red,
          localApiIssue: api.status()?.issue,
          repoUrl: (await x.repo()).url,
        ).toJson());
      }),
      'unlock': Command('Break the device-test lock and stop a local API left running', (ctx, args) async {
        final x = io(ctx);
        final broken = (await x.locks()).forceBreak(LockKind.device);
        final stopped = await (await localApiOf(x)).stop();
        return CliResult.ok({'broken': broken?.toJson(), 'localApiStopped': stopped});
      }),
      'cleanup': Command('Remove a finished feature\'s worktree and local branch', (ctx, args) async {
        final x = io(ctx);
        final run = x.requireRun(intIssue(args));
        if (run.state != RunState.released && run.state != RunState.dropped) {
          throw UsageError('#${run.issue} is not finished (${run.state.json})');
        }
        final git = Git(ctx.proc, ctx.repoRoot);
        await git.removeWorktree(run.worktree);
        try {
          await git.deleteBranch(run.branch);
        } on GitException {
          // Already deleted with the merge, or never pushed.
        }
        return CliResult.ok({'removed': run.worktree});
      }),
    };
