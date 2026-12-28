import 'dart:convert';
import 'dart:io';

import 'cli.dart';
import 'clock.dart';
import 'config.dart';
import 'process.dart';

const _pollEvery = Duration(seconds: 3);
const _logLines = 40;

class LocalApiState {
  final int pid;
  final int issue;
  final String worktree;
  final DateTime startedAt;
  final String? sha; // the commit it was built from
  LocalApiState(this.pid, this.issue, this.worktree, this.startedAt, this.sha);

  Map<String, Object?> toJson() =>
      {'pid': pid, 'issue': issue, 'worktree': worktree, 'startedAt': startedAt.toUtc().toIso8601String(), 'sha': sha};
  factory LocalApiState.fromJson(Map j) =>
      LocalApiState(j['pid'], j['issue'], j['worktree'], DateTime.parse(j['startedAt']), j['sha']);
}

class LocalApiResult {
  final bool ok;
  final bool reused;
  final String? url;
  final String? code;
  final String? problem;
  final String? next;
  final String? details;
  LocalApiResult.up(this.url, {this.reused = false})
      : ok = true, code = null, problem = null, next = null, details = null;
  LocalApiResult.failed(this.code, this.problem, this.next, {this.details})
      : ok = false, reused = false, url = null;

  Map<String, Object?> toJson() => ok
      ? {'ok': true, 'url': url, 'reused': reused}
      : {'ok': false, 'code': code, 'problem': problem, 'next': next};
}

/// The API built from a feature branch, run on this machine for pre-merge
/// device runs (research R11). One at a time — the device lock guarantees it.
/// Its pid lives in the git common dir so any later `ff` call can stop it.
class LocalApi {
  final String commonDir;
  final FactoryConfig config;
  final ProcessRunner proc;
  final Clock clock;
  final HttpProbe probe;
  final Delay delay;
  LocalApi({required this.commonDir, required this.config, required this.proc, required this.clock,
      required this.probe, required this.delay});

  String get _dir => '$commonDir/feature-factory';
  File get _stateFile => File('$_dir/local-api.json');
  String get logFile => '$_dir/local-api.log';

  LocalApiState? status() =>
      _stateFile.existsSync() ? LocalApiState.fromJson(jsonDecode(_stateFile.readAsStringSync()) as Map) : null;

  Future<LocalApiResult> start({required int issue, required String worktree, required String sha, void Function()? onStarted}) async {
    final health = config.localApiHealthUrl;
    final current = status();
    var stoppedOurs = false;
    if (current != null) {
      if (current.issue == issue && current.worktree == worktree && current.sha == sha && await probe(health)) {
        return LocalApiResult.up(config.localApiEmulatorUrl, reused: true);
      }
      await stop();
      stoppedOurs = true;
    }
    if (!stoppedOurs && await probe(health)) {
      return LocalApiResult.failed(
        'local-api-port-busy',
        'something not started by the factory is already answering $health, so the device run would test that '
            'instead of this branch',
        'stop the API you have running on this machine, then /feature-factory $issue',
      );
    }

    Directory(_dir).createSync(recursive: true);
    File(logFile).writeAsStringSync('');
    final pid = await proc.startDetached(config.localApiStart, cwd: worktree, logFile: logFile);
    _stateFile.writeAsStringSync(jsonEncode(LocalApiState(pid, issue, worktree, clock.now(), sha).toJson()));
    onStarted?.call();

    final timeout = config.localApiStartupTimeout;
    final deadline = clock.now().add(timeout);
    while (clock.now().isBefore(deadline)) {
      if (await probe(health)) return LocalApiResult.up(config.localApiEmulatorUrl);
      await delay(_pollEvery);
    }
    final log = _tail(logFile);
    await stop();
    return LocalApiResult.failed(
      'local-api-failed',
      'the local API (${config.localApiStart}) did not answer $health within ${timeout.inSeconds} s',
      'read the API output below, fix it (or local_api.start in the config), then /feature-factory $issue',
      details: log,
    );
  }

  /// Stops the factory's local API, if one is recorded. True when one was.
  Future<bool> stop() async {
    final s = status();
    if (s == null) return false;
    await proc.kill(s.pid);
    _stateFile.deleteSync();
    return true;
  }

  static String _tail(String path) {
    final f = File(path);
    if (!f.existsSync()) return '';
    final lines = f.readAsStringSync().trimRight().split(RegExp(r'\r?\n'));
    return lines.skip(lines.length > _logLines ? lines.length - _logLines : 0).join('\n');
  }
}
