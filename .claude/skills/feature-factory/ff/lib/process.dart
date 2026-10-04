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

/// `adb`/`emulator` live under the Android SDK, which a fresh shell often
/// doesn't have on PATH even when the SDK itself is installed (found
/// 2026-10-04: every `ff` call needed its own manual PATH export). Rather
/// than documenting a PATH-editing install step, every subprocess `ff`
/// starts gets these directories appended to its own PATH automatically, so
/// nothing needs installing beyond the SDK itself — `ANDROID_HOME`/
/// `ANDROID_SDK_ROOT` if set, else the Windows default install location.
List<String> androidSdkDirs() {
  final home = Platform.environment['ANDROID_HOME'] ??
      Platform.environment['ANDROID_SDK_ROOT'] ??
      (Platform.environment['LOCALAPPDATA'] == null ? null : '${Platform.environment['LOCALAPPDATA']}/Android/Sdk');
  if (home == null) return const [];
  return [
    for (final d in ['$home/platform-tools', '$home/emulator'])
      if (Directory(d).existsSync()) d,
  ];
}

Map<String, String> _withAndroidSdkPath(Map<String, String>? overrides) {
  final extra = androidSdkDirs();
  if (extra.isEmpty) return overrides ?? const {};
  final base = {...Platform.environment, ...?overrides};
  final pathKey = base.keys.firstWhere((k) => k.toUpperCase() == 'PATH', orElse: () => 'PATH');
  final sep = Platform.isWindows ? ';' : ':';
  final current = (base[pathKey] ?? '').split(sep).where((s) => s.isNotEmpty).toSet();
  final missing = extra.where((d) => !current.contains(d));
  if (missing.isEmpty) return overrides ?? const {};
  return {...?overrides, pathKey: [base[pathKey] ?? '', ...missing].where((s) => s.isNotEmpty).join(sep)};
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
          workingDirectory: cwd, environment: _withAndroidSdkPath(environment), runInShell: Platform.isWindows,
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
          workingDirectory: cwd, environment: _withAndroidSdkPath(null), mode: ProcessStartMode.detached);
      return p.pid;
    }
    final redirected = '$shellCommand >> "$logFile" 2>&1';
    final p = await Process.start('sh', ['-c', redirected],
        workingDirectory: cwd, environment: _withAndroidSdkPath(null), mode: ProcessStartMode.detached);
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
