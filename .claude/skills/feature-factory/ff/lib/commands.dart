import 'cli.dart';
import 'config.dart';
import 'doctor.dart';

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
};
