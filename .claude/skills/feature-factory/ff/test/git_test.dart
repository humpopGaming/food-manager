import 'package:ff/git.dart';
import 'package:ff/process.dart';
import 'package:test/test.dart';

import 'fakes/fake_process.dart';

void main() {
  group('2026-10-02 additions', () {
    test('isAncestor maps exit 0/1 to true/false and other failures to an error', () async {
      final p = FakeProcessRunner()
        ..on('git merge-base --is-ancestor a b', const ProcResult(0))
        ..on('git merge-base --is-ancestor a c', const ProcResult(1))
        ..on('git merge-base --is-ancestor a z', const ProcResult(128, '', 'Not a valid commit name z'));
      final g = Git(p, '/wt');
      expect(await g.isAncestor('a', 'b'), isTrue);
      expect(await g.isAncestor('a', 'c'), isFalse);
      expect(() => g.isAncestor('a', 'z'), throwsA(isA<GitException>()));
    });

    test('head, filesInCommit, checkoutDetached, tagCommit use the exact argv', () async {
      final p = FakeProcessRunner()
        ..on('git rev-parse HEAD', const ProcResult(0, 'abc\n'))
        ..on('git diff --name-only m^ m', const ProcResult(0, 'a\nb\n'))
        ..on('git checkout -q --detach m', const ProcResult(0))
        ..on('git fetch -q --tags origin', const ProcResult(0))
        ..on('git rev-list -n 1 v1+2', const ProcResult(0, 'sha\n'));
      final g = Git(p, '/wt');
      expect(await g.head(), 'abc');
      expect(await g.filesInCommit('m'), ['a', 'b']);
      await g.checkoutDetached('m');
      expect(await g.tagCommit('v1+2'), 'sha');
      expect(p.lines, contains('git fetch -q --tags origin'));
    });
  });

  test('commonDir resolves a relative answer against the working dir', () async {
    final p = FakeProcessRunner()..on('git rev-parse --git-common-dir', const ProcResult(0, '.git\n'));
    expect(await Git(p, '/repo').commonDir(), '/repo/.git');
    final p2 = FakeProcessRunner()
      ..on('git rev-parse --git-common-dir', const ProcResult(0, 'C:/repos/food-manager/.git\n'));
    expect(await Git(p2, 'C:/repos/wt').commonDir(), 'C:/repos/food-manager/.git');
  });

  test('exact argv for each operation, run in the given directory', () async {
    final p = FakeProcessRunner()
      ..on('git', const ProcResult(0, 'abc123\n'))
      ..on('git diff --cached --quiet', const ProcResult(1));
    final g = Git(p, '/wt');
    await g.fetch();
    await g.mergeBase('origin/main');
    await g.addWorktree('/wts/022-x', '022-x', from: 'origin/main');
    await g.removeWorktree('/wts/022-x');
    await g.deleteBranch('022-x');
    await g.push('022-x');
    await g.commitPaths(['specs/022-x'], 'docs: log');
    expect(p.lines.toList(), [
      'git fetch -q origin',
      'git merge-base HEAD origin/main',
      'git worktree add -b 022-x /wts/022-x origin/main',
      'git worktree remove /wts/022-x',
      'git branch -D 022-x',
      'git push origin --delete 022-x',
      'git push -q -u origin 022-x',
      'git add -- specs/022-x',
      'git diff --cached --quiet',
      'git commit -q -m docs: log',
      'git rev-parse HEAD',
    ]);
    expect(p.calls.every((c) => c.cwd == '/wt'), isTrue);
  });

  test('commitPaths returns null and makes no commit when nothing is staged', () async {
    final p = FakeProcessRunner()
      ..on('git add', const ProcResult(0))
      ..on('git diff --cached --quiet', const ProcResult(0));
    expect(await Git(p, '/wt').commitPaths(['a'], 'm'), isNull);
    expect(p.called('git commit'), isFalse);
  });

  test('changedFiles lists files vs base', () async {
    final p = FakeProcessRunner()
      ..on('git diff --name-only abc HEAD', const ProcResult(0, 'lib/a.dart\r\ninfra/x.tf\n\n'));
    expect(await Git(p, '/wt').changedFiles('abc'), ['lib/a.dart', 'infra/x.tf']);
  });

  test('remote branch names and tree listing', () async {
    final p = FakeProcessRunner()
      ..on('git ls-remote --heads origin', const ProcResult(0, 'sha1\trefs/heads/main\nsha2\trefs/heads/022-x\n'))
      ..on('git ls-tree --name-only origin/main specs/', const ProcResult(0, 'specs/020-a\nspecs/021-b\n'));
    final g = Git(p, '/wt');
    expect(await g.remoteBranches(), ['main', '022-x']);
    expect(await g.listTree('origin/main', 'specs/'), ['specs/020-a', 'specs/021-b']);
  });

  test('failure throws GitException naming the command', () async {
    final p = FakeProcessRunner()..on('git worktree add', const ProcResult(128, '', 'already exists'));
    expect(() => Git(p, '/wt').addWorktree('/p', 'b', from: 'main'),
        throwsA(isA<GitException>().having((e) => '$e', 'text', contains('already exists'))));
  });
}
