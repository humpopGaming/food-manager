import 'dart:convert';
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
  Future<ProcResult> run(String cmd, List<String> args, {String? cwd, Map<String, String>? environment});

  /// Starts [shellCommand] in the background, outliving `ff`, with its output
  /// appended to [logFile]. Returns the process id.
  Future<int> startDetached(String shellCommand, {required String cwd, required String logFile});

  /// Stops [pid] and everything it started. False if it was not running.
  Future<bool> kill(int pid);
}

class SystemProcessRunner implements ProcessRunner {
  const SystemProcessRunner();

  @override
  Future<ProcResult> run(String cmd, List<String> args, {String? cwd, Map<String, String>? environment}) async {
    try {
      // `gh`/`git` always write UTF-8; Process.run defaults to the system codepage on
      // Windows (cp1252/850), which mangles em dashes etc. in every issue/comment body
      // ff reads (found live: a bug-triage comment round-tripped "—" as "â€”"). Force
      // UTF-8 on both streams regardless of platform.
      final r = await Process.run(cmd, args,
          workingDirectory: cwd, environment: environment, runInShell: Platform.isWindows,
          stdoutEncoding: utf8, stderrEncoding: utf8);
      return ProcResult(r.exitCode, '${r.stdout}', '${r.stderr}');
    } on ProcessException catch (e) {
      // Tool not on PATH: report as a failed command, not a crash.
      return ProcResult(127, '', e.message);
    }
  }

  @override
  Future<int> startDetached(String shellCommand, {required String cwd, required String logFile}) async {
    File(logFile).parent.createSync(recursive: true);
    if (Platform.isWindows) {
      // `cmd /c "<shellCommand> >> "<logFile>" 2>&1"` corrupts the command line: Dart's own
      // argv-escaping wraps the whole `redirected` string in quotes because it contains
      // spaces, colliding with the quotes already embedded around `logFile`, so cmd.exe
      // mis-parses it (found live: the log file was never created at all, and `dotnet run`
      // started with its output going nowhere — see process_test.dart). A one-line batch
      // script sidesteps Dart's argv quoting entirely: `cmd /c <scriptPath>` is a single
      // clean token.
      final script = File('${File(logFile).parent.path}/${_uniqueName()}.cmd')
        ..writeAsStringSync('@echo off\r\n$shellCommand >> "$logFile" 2>&1\r\n');
      final p = await Process.start('cmd', ['/c', script.path],
          workingDirectory: cwd, mode: ProcessStartMode.detached);
      return p.pid;
    }
    final redirected = '$shellCommand >> "$logFile" 2>&1';
    final p = await Process.start('sh', ['-c', redirected], workingDirectory: cwd, mode: ProcessStartMode.detached);
    return p.pid;
  }

  String _uniqueName() => 'ff-detached-${DateTime.now().microsecondsSinceEpoch}';

  @override
  Future<bool> kill(int pid) async {
    final r = Platform.isWindows
        ? await run('taskkill', ['/PID', '$pid', '/T', '/F'])
        : await run('sh', ['-c', 'pkill -TERM -P $pid; kill -TERM $pid']);
    return r.ok;
  }
}
