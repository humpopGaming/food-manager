import 'dart:io';

import 'begin.dart';
import 'cli.dart';
import 'git.dart';
import 'config.dart';
import 'doctor.dart';
import 'github.dart';
import 'setup.dart';

/// `<skill>/templates`, found relative to `<skill>/ff/bin/ff.dart`.
String templatesDir() => '${File.fromUri(Platform.script).parent.parent.parent.path}/templates';

GitHub githubFor(CliContext ctx) => GhCliGitHub(ctx.proc, repoRoot: ctx.repoRoot, dryRun: ctx.dryRun);

/// Loads the config or stops with exit 3.
FactoryConfig requireConfig(CliContext ctx) {
  final r = FactoryConfig.load(ctx.repoRoot);
  if (!r.ok) throw ConfigProblems(r.problems);
  return r.config!;
}

final ffCommands = <String, Command>{
  'doctor': Command('Validate config, tools, auth and labels', (ctx, args) async {
    final config = requireConfig(ctx);
    final report = await Doctor(ctx.repoRoot, config, ctx.proc).run();
    if (!report.ok) throw ConfigProblems(report.problems);
    return CliResult.ok(report.toJson());
  }),
  'setup': Command('Draft the config; with --write, write it plus the issue form and labels',
      (ctx, args) async {
    final r = await runSetup(
      repoRoot: ctx.repoRoot,
      templatesDir: templatesDir(),
      github: githubFor(ctx),
      write: args['write'] as bool,
    );
    return CliResult.ok(r.toJson());
  }, configure: (p) => p.addFlag('write', negatable: false)),
  'begin': Command('Stage 1 start: create worktree, branch, spec folder and run state', (ctx, args) async {
    final config = requireConfig(ctx);
    final gh = githubFor(ctx);
    final issue = await gh.issue(intIssue(args));
    final r = await beginRun(
      repoRoot: ctx.repoRoot,
      config: config,
      git: Git(ctx.proc, ctx.repoRoot),
      issue: issue,
      repoUrl: (await gh.repo()).url,
      clock: ctx.clock,
    );
    return CliResult.ok(r.toJson());
  }),
};
