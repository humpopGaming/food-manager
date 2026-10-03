import 'dart:convert';
import 'dart:io';

import 'package:ff/cli.dart';
import 'package:ff/clock.dart';
import 'package:ff/commands.dart';
import 'package:ff/process.dart';

/// Entry point for the `ff` helper CLI (feature-factory's SKILL.md `{FF}`).
/// Every real call passes `--repo-root` and `--session` explicitly (see
/// SKILL.md "Setup for this invocation"), so the base `repoRoot` here is
/// just a harmless default for a stray invocation with neither.
Future<void> main(List<String> args) async {
  final result = await Cli(ffCommands).run(
    args,
    CliContext(
      repoRoot: Directory.current.path,
      proc: SystemProcessRunner(),
      clock: SystemClock(),
    ),
  );
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(result.json));
  exit(result.exitCode);
}
