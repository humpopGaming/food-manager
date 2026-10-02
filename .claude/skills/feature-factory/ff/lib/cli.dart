import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';

import 'clock.dart';
import 'config.dart';
import 'process.dart';
import 'run_state.dart';

/// Thrown by a command to stop with exit 2 and a recorded block.
class FfBlocked implements Exception {
  final Blocked blocked;
  FfBlocked(this.blocked);
}

/// Thrown when the config or environment is unusable: exit 3.
class ConfigProblems implements Exception {
  final List<Problem> problems;
  ConfigProblems(this.problems);
}

class UsageError implements Exception {
  final String message;
  UsageError(this.message);
}

class CliResult {
  final int exitCode;
  final Map<String, Object?> json;
  CliResult(this.exitCode, this.json);
  factory CliResult.ok(Map<String, Object?> json) => CliResult(0, json);
  String get output => jsonEncode(json);
}

/// Answers whether [url] responds with a 2xx, for health checks.
typedef HttpProbe = Future<bool> Function(String url);

/// Waits; a seam so polling loops run instantly in tests.
typedef Delay = Future<void> Function(Duration d);

/// Hosts whose self-signed dev certificate is accepted by the probe.
const _localHosts = {'localhost', '127.0.0.1', '10.0.2.2'};

Future<bool> systemHttpProbe(String url) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..badCertificateCallback = (_, host, __) => _localHosts.contains(host);
  try {
    final res = await (await client.getUrl(Uri.parse(url))).close().timeout(const Duration(seconds: 10));
    await res.drain<void>();
    return res.statusCode >= 200 && res.statusCode < 300;
  } on Exception {
    return false;
  } finally {
    client.close(force: true);
  }
}

Future<void> systemDelay(Duration d) => Future<void>.delayed(d);

/// What every command gets: where the repo is and the seams to the outside world.
class CliContext {
  final String repoRoot;
  final ProcessRunner proc;
  final Clock clock;
  final bool dryRun;
  final String sessionId;
  final HttpProbe probe;
  final Delay delay;
  const CliContext({
    required this.repoRoot,
    required this.proc,
    required this.clock,
    this.dryRun = false,
    this.sessionId = 'unknown',
    this.probe = systemHttpProbe,
    this.delay = systemDelay,
  });

  CliContext copyWith({String? repoRoot, bool? dryRun, String? sessionId}) => CliContext(
      repoRoot: repoRoot ?? this.repoRoot,
      proc: proc,
      clock: clock,
      dryRun: dryRun ?? this.dryRun,
      sessionId: sessionId ?? this.sessionId,
      probe: probe,
      delay: delay);
}

typedef CommandFn = Future<CliResult> Function(CliContext ctx, ArgResults args);

class Command {
  final String help;
  final CommandFn fn;
  final void Function(ArgParser)? configure;
  const Command(this.help, this.fn, {this.configure});
}

int intIssue(ArgResults args) {
  final v = int.tryParse('${args['issue'] ?? ''}');
  if (v == null) throw UsageError('this command needs --issue <number>');
  return v;
}

class Cli {
  final Map<String, Command> commands;
  Cli(this.commands);

  ArgParser _parser(Command c) {
    final p = ArgParser()
      ..addOption('issue')
      ..addOption('repo-root')
      ..addOption('session')
      ..addFlag('dry-run', negatable: false);
    c.configure?.call(p);
    return p;
  }

  Future<CliResult> run(List<String> argv, CliContext base) async {
    if (argv.isEmpty || !commands.containsKey(argv.first)) {
      final name = argv.isEmpty ? '' : argv.first;
      return CliResult(1, {
        'error': argv.isEmpty ? 'no command given' : 'unknown command "$name"',
        'commands': commands.keys.toList(),
      });
    }
    final cmd = commands[argv.first]!;
    try {
      final args = _parser(cmd).parse(argv.skip(1).toList());
      final ctx = base.copyWith(
        repoRoot: args['repo-root'] as String?,
        dryRun: (args['dry-run'] as bool) || base.dryRun,
        sessionId: args['session'] as String?,
      );
      return await cmd.fn(ctx, args);
    } on FormatException catch (e) {
      return CliResult(1, {'error': 'usage: ${e.message}'});
    } on UsageError catch (e) {
      return CliResult(1, {'error': 'usage: ${e.message}'});
    } on FfBlocked catch (e) {
      return CliResult(2, {'blocked': e.blocked.toJson()});
    } on ConfigProblems catch (e) {
      return CliResult(3, {
        'ok': false,
        'problems': [...e.problems.map((p) => p.toJson())],
        'problemLines': [...e.problems.map((p) => '$p')],
      });
    } catch (e, st) {
      return CliResult(1, {'error': '$e', 'stack': '$st'});
    }
  }
}
