import 'dart:io';

/// Result of an external command. [exitCode] is authoritative.
class ProcResult {
  final int exitCode;
  final String stdout;
  final String stderr;

  const ProcResult(this.exitCode, [this.stdout = '', this.stderr = '']);

  bool get ok => exitCode == 0;
}

/// The single seam through which `ff` touches `gh`, `git`, `adb`, etc.,
/// so every rule can be tested without a network or a device.
abstract class ProcessRunner {
  Future<ProcResult> run(String cmd, List<String> args, {String? cwd});
}

class SystemProcessRunner implements ProcessRunner {
  const SystemProcessRunner();

  @override
  Future<ProcResult> run(String cmd, List<String> args, {String? cwd}) async {
    try {
      final r = await Process.run(cmd, args,
          workingDirectory: cwd, runInShell: Platform.isWindows);
      return ProcResult(r.exitCode, '${r.stdout}', '${r.stderr}');
    } on ProcessException catch (e) {
      // Tool not on PATH: report as a failed command, not a crash.
      return ProcResult(127, '', e.message);
    }
  }
}
