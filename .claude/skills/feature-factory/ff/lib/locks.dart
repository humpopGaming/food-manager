import 'dart:convert';
import 'dart:io';

import 'clock.dart';

/// `device`: the one emulator + dev-backend lock. `run`: one session per issue.
enum LockKind { device, run }

class LockInfo {
  final int issue;
  final String sessionId;
  final DateTime since;
  final String? branchOnDev;
  final bool stale;
  LockInfo(this.issue, this.sessionId, this.since, this.branchOnDev, this.stale);

  Map<String, Object?> toJson() => {
        'issue': issue,
        'sessionId': sessionId,
        'since': since.toUtc().toIso8601String(),
        'branchOnDev': branchOnDev,
        'stale': stale,
      };
}

class AcquireResult {
  final bool acquired;
  final LockInfo? holder;
  AcquireResult(this.acquired, this.holder);
  Map<String, Object?> toJson() => {'acquired': acquired, 'holder': holder?.toJson()};
}

/// Lock files live in `<git-common-dir>/feature-factory/`, shared by every
/// worktree and never committed (research R5). Stale locks are reported,
/// never broken automatically.
class Locks {
  final String commonDir;
  final Clock clock;
  final Duration staleAfter;
  Locks(this.commonDir, this.clock, this.staleAfter);

  Directory get _dir => Directory('$commonDir/feature-factory');

  File _file(LockKind kind, int? issue) =>
      File('${_dir.path}/${kind == LockKind.device ? 'device-test' : 'run-$issue'}.lock.json');

  LockInfo? _read(File f) {
    if (!f.existsSync()) return null;
    final j = jsonDecode(f.readAsStringSync()) as Map;
    final since = DateTime.parse(j['since']);
    return LockInfo(j['issue'], j['sessionId'], since, j['branchOnDev'],
        clock.now().difference(since) > staleAfter);
  }

  void _write(File f, int issue, String sessionId, DateTime since, String? branchOnDev, {bool exclusive = false}) {
    _dir.createSync(recursive: true);
    final body = jsonEncode({
      'issue': issue,
      'sessionId': sessionId,
      'since': since.toUtc().toIso8601String(),
      'branchOnDev': branchOnDev,
    });
    if (exclusive) {
      f.createSync(exclusive: true); // throws if another process got there first
    }
    f.writeAsStringSync(body);
  }

  LockInfo? show(LockKind kind, {int? issue}) => _read(_file(kind, issue));

  AcquireResult acquire(LockKind kind, {required int issue, required String sessionId, String? branchOnDev}) {
    final f = _file(kind, issue);
    final current = _read(f);
    if (current != null) {
      final mine = kind == LockKind.device ? current.issue == issue : current.sessionId == sessionId;
      if (!mine) return AcquireResult(false, current);
      _write(f, issue, sessionId, current.since, branchOnDev ?? current.branchOnDev);
      return AcquireResult(true, _read(f));
    }
    try {
      _write(f, issue, sessionId, clock.now(), branchOnDev, exclusive: true);
    } on FileSystemException {
      return AcquireResult(false, _read(f));
    }
    return AcquireResult(true, _read(f));
  }

  bool release(LockKind kind, {required int issue, String? sessionId}) {
    final f = _file(kind, issue);
    final current = _read(f);
    if (current == null) return false;
    final mine = kind == LockKind.device ? current.issue == issue : current.sessionId == sessionId;
    if (!mine) return false;
    f.deleteSync();
    return true;
  }

  LockInfo? forceBreak(LockKind kind, {int? issue}) {
    final f = _file(kind, issue);
    final current = _read(f);
    if (current != null) f.deleteSync();
    return current;
  }

  void setBranchOnDev(int issue, String branch) {
    final f = _file(LockKind.device, null);
    final current = _read(f);
    if (current == null || current.issue != issue) return;
    _write(f, issue, current.sessionId, current.since, branch);
  }

  List<LockInfo> runLocks() {
    if (!_dir.existsSync()) return const [];
    return [
      for (final f in _dir.listSync().whereType<File>())
        if (RegExp(r'run-\d+\.lock\.json$').hasMatch(f.path)) _read(f)!,
    ];
  }
}
