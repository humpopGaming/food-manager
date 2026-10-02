import 'package:ff/process.dart';

typedef Responder = ProcResult Function(String cmd, List<String> args);

/// A recorded call, as one space-joined command line.
class Call {
  final String cmd;
  final List<String> args;
  final String? cwd;
  final Map<String, String>? environment;
  Call(this.cmd, this.args, this.cwd, [this.environment]);
  String get line => ([cmd, ...args]).join(' ');
  @override
  String toString() => line;
}

/// Scripted [ProcessRunner]. Responses match on command-line prefix; the
/// longest matching prefix wins. Unscripted calls fail with exit 127 so a
/// missing script shows up as a clear test failure rather than a hang.
class FakeProcessRunner implements ProcessRunner {
  final _scripts = <String, Responder>{};
  final calls = <Call>[];

  /// Background processes started, as `pid → shell command`, and killed pids.
  final started = <int, String>{};
  final startedCwd = <int, String>{};
  final killed = <int>[];
  var _nextPid = 4000;

  void on(String prefix, ProcResult result) => _scripts[prefix] = (_, __) => result;

  void onRespond(String prefix, Responder r) => _scripts[prefix] = r;

  Iterable<String> get lines => calls.map((c) => c.line);

  bool called(String prefix) => lines.any((l) => l.startsWith(prefix));

  @override
  Future<ProcResult> run(String cmd, List<String> args, {String? cwd, Map<String, String>? environment}) async {
    final call = Call(cmd, args, cwd, environment);
    calls.add(call);
    String? best;
    for (final p in _scripts.keys) {
      if (call.line.startsWith(p) && (best == null || p.length > best.length)) {
        best = p;
      }
    }
    if (best == null) return ProcResult(127, '', 'unscripted: ${call.line}');
    return _scripts[best]!(cmd, args);
  }

  @override
  Future<int> startDetached(String shellCommand, {required String cwd, required String logFile}) async {
    final pid = _nextPid++;
    started[pid] = shellCommand;
    startedCwd[pid] = cwd;
    return pid;
  }

  @override
  Future<bool> kill(int pid) async {
    killed.add(pid);
    return started.containsKey(pid);
  }
}
