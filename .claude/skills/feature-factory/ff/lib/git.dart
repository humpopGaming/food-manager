import 'process.dart';

class GitException implements Exception {
  final String command;
  final String stderr;
  GitException(this.command, this.stderr);
  @override
  String toString() => 'git failed: $command — ${stderr.trim()}';
}

List<String> _lines(String s) =>
    s.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

/// git operations for one working directory (a checkout or worktree).
class Git {
  final ProcessRunner proc;
  final String cwd;
  Git(this.proc, this.cwd);

  Future<String> _git(List<String> args) async {
    final r = await proc.run('git', args, cwd: cwd);
    if (!r.ok) throw GitException('git ${args.join(' ')}', r.stderr.isEmpty ? r.stdout : r.stderr);
    return r.stdout;
  }

  /// The directory shared by every worktree of this repo (holds the locks).
  Future<String> commonDir() async {
    final d = (await _git(['rev-parse', '--git-common-dir'])).trim().replaceAll(r'\', '/');
    final absolute = d.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(d);
    return absolute ? d : '$cwd/$d';
  }

  Future<void> fetch() => _git(['fetch', '-q', 'origin']);

  Future<String> mergeBase(String ref) async => (await _git(['merge-base', 'HEAD', ref])).trim();

  Future<List<String>> changedFiles(String base) async => _lines(await _git(['diff', '--name-only', base, 'HEAD']));

  /// Files that differ between two commits (`from` → `to`).
  Future<List<String>> changedFilesBetween(String from, String to) async =>
      _lines(await _git(['diff', '--name-only', from, to]));

  Future<void> addWorktree(String path, String branch, {required String from}) =>
      _git(['worktree', 'add', '-b', branch, path, from]);

  Future<void> removeWorktree(String path) => _git(['worktree', 'remove', path]);

  Future<void> deleteBranch(String branch) async {
    await _git(['branch', '-D', branch]);
    await _git(['push', 'origin', '--delete', branch]);
  }

  Future<void> push(String branch) => _git(['push', '-q', '-u', 'origin', branch]);

  /// Stages [paths] and commits them. Returns the new sha, or null when there
  /// was nothing to commit (so re-running a step never makes an empty commit).
  Future<String?> commitPaths(List<String> paths, String message) async {
    await _git(['add', '--', ...paths]);
    final staged = await proc.run('git', ['diff', '--cached', '--quiet'], cwd: cwd);
    if (staged.ok) return null;
    await _git(['commit', '-q', '-m', message]);
    return (await _git(['rev-parse', 'HEAD'])).trim();
  }

  Future<List<String>> remoteBranches() async =>
      _lines(await _git(['ls-remote', '--heads', 'origin'])).map((l) => l.split('refs/heads/').last).toList();

  Future<List<String>> listTree(String ref, String path) async =>
      _lines(await _git(['ls-tree', '--name-only', ref, path]));

  Future<String> head() async => (await _git(['rev-parse', 'HEAD'])).trim();

  /// True when [ancestor] is contained in [descendant] (or is it).
  Future<bool> isAncestor(String ancestor, String descendant) async {
    final r = await proc.run('git', ['merge-base', '--is-ancestor', ancestor, descendant], cwd: cwd);
    if (r.exitCode == 0) return true;
    if (r.exitCode == 1) return false;
    throw GitException('git merge-base --is-ancestor $ancestor $descendant', r.stderr);
  }

  /// Files changed by [sha] against its first parent.
  Future<List<String>> filesInCommit(String sha) async => _lines(await _git(['diff', '--name-only', '$sha^', sha]));

  Future<void> checkoutDetached(String sha) => _git(['checkout', '-q', '--detach', sha]);

  Future<String> tagCommit(String tag) async {
    await _git(['fetch', '-q', '--tags', 'origin']);
    return (await _git(['rev-list', '-n', '1', tag])).trim();
  }
}
