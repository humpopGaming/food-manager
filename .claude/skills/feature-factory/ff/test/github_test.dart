import 'dart:convert';
import 'dart:io';

import 'package:ff/github.dart';
import 'package:ff/labels.dart';
import 'package:ff/process.dart';
import 'package:test/test.dart';

import 'fakes/fake_process.dart';

String issueJson({List<Map<String, Object?>> comments = const []}) => jsonEncode({
      'number': 42,
      'title': 'Per-store lists',
      'body': '### Problem\nx',
      'state': 'OPEN',
      'author': {'login': 'tony'},
      'labels': [
        {'name': 'factory:idea'},
        {'name': 'enhancement'},
      ],
      'comments': comments,
    });

Map<String, Object?> comment(int id, String body, {String login = 'tony', String at = '2026-10-01T12:00:00Z'}) => {
      'id': 'IC_node$id',
      'author': {'login': login},
      'body': body,
      'createdAt': at,
      'url': 'https://github.com/o/r/issues/42#issuecomment-$id',
    };

late Directory tmp;
GhCliGitHub gh(FakeProcessRunner p, {bool dryRun = false}) =>
    GhCliGitHub(p, repoRoot: '/repo', tempDir: tmp.path, dryRun: dryRun);

int writes(FakeProcessRunner p) => p.calls
    .where((c) => c.line.startsWith('gh api -X') || c.line.startsWith('gh issue edit') ||
        c.line.startsWith('gh pr create') || c.line.startsWith('gh issue close') ||
        c.line.startsWith('gh label create'))
    .length;

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('ff_gh_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('issue() parses gh issue view JSON, including numeric comment ids', () async {
    final p = FakeProcessRunner()
      ..on('gh issue view 42', ProcResult(0, issueJson(comments: [comment(1001, '/go')])));
    final i = await gh(p).issue(42);
    expect(i.title, 'Per-store lists');
    expect(i.labels, {'factory:idea', 'enhancement'});
    expect(i.open, isTrue);
    expect(i.comments.single.id, 1001);
    expect(i.comments.single.author, 'tony');
    expect(i.comments.single.createdAt, DateTime.utc(2026, 10, 1, 12));
    expect(p.lines.single, 'gh issue view 42 --json number,title,body,labels,comments,state,author');
  });

  test('repo() returns owner login and url', () async {
    final p = FakeProcessRunner()
      ..on('gh repo view', const ProcResult(0, '{"owner":{"login":"humpop"},"url":"https://github.com/humpop/r"}'));
    final r = await gh(p).repo();
    expect(r.owner, 'humpop');
    expect(r.url, 'https://github.com/humpop/r');
  });

  test('upsertMarkedComment posts once when no marked comment exists', () async {
    late String sent;
    final p = FakeProcessRunner()
      ..on('gh issue view 42', ProcResult(0, issueJson(comments: [comment(5, 'hello')])))
      ..onRespond('gh api -X POST', (_, args) {
        // The body file is removed after the call, so read it while the call runs.
        final bodyArg = args.firstWhere((a) => a.startsWith('body=@'));
        sent = File(bodyArg.substring('body=@'.length)).readAsStringSync();
        return const ProcResult(0, '{"id":777,"html_url":"https://x#issuecomment-777"}');
      });
    final id = await gh(p).upsertMarkedComment(42, 'status', 'body text');
    expect(id, 777);
    expect(writes(p), 1);
    final post = p.calls.firstWhere((c) => c.line.startsWith('gh api -X POST'));
    expect(post.args, containsAllInOrder(['repos/{owner}/{repo}/issues/42/comments']));
    expect(tmp.listSync(), isEmpty, reason: 'temp body file cleaned up');
    expect(sent, startsWith('<!-- feature-factory:status -->'));
    expect(sent, contains('body text'));
  });

  test('upsertMarkedComment edits the existing marked comment instead of posting', () async {
    final p = FakeProcessRunner()
      ..on('gh issue view 42', ProcResult(0,
          issueJson(comments: [comment(9, '<!-- feature-factory:status -->\nold')])))
      ..on('gh api -X PATCH', const ProcResult(0, '{"id":9}'));
    final id = await gh(p).upsertMarkedComment(42, 'status', '<!-- feature-factory:status -->\nnew');
    expect(id, 9);
    expect(writes(p), 1);
    expect(p.called('gh api -X PATCH repos/{owner}/{repo}/issues/comments/9'), isTrue);
  });

  test('setLabels sends one edit, nothing when there is no change', () async {
    final p = FakeProcessRunner()..on('gh issue edit', const ProcResult(0));
    await gh(p).setLabels(42, const LabelDiff(['factory:research-done'], ['factory:idea']));
    await gh(p).setLabels(42, const LabelDiff([], []));
    expect(p.lines.toList(),
        ['gh issue edit 42 --add-label factory:research-done --remove-label factory:idea']);
  });

  test('ensurePr reuses an existing PR for the branch', () async {
    final p = FakeProcessRunner()
      ..on('gh pr list --head 022-x', const ProcResult(0, '[{"number":57,"state":"OPEN"}]'));
    final n = await gh(p).ensurePr(branch: '022-x', title: 't', body: 'b');
    expect(n, 57);
    expect(p.called('gh pr create'), isFalse);
  });

  test('ensurePr creates one when none exists', () async {
    final p = FakeProcessRunner()
      ..on('gh pr list --head 022-x', const ProcResult(0, '[]'))
      ..on('gh pr create', const ProcResult(0, 'https://github.com/o/r/pull/58\n'));
    expect(await gh(p).ensurePr(branch: '022-x', title: 't', body: 'b'), 58);
    expect(p.called('gh pr create --head 022-x --base main --title t --body-file'), isTrue);
  });

  test('pr() reports state and merged flag', () async {
    final p = FakeProcessRunner()
      ..on('gh pr view 57', const ProcResult(0, '{"number":57,"state":"MERGED","mergedAt":"2026-10-02T10:00:00Z","mergeCommit":{"oid":"abc"}}'));
    final pr = await gh(p).pr(57);
    expect(pr.merged, isTrue);
    expect(pr.closedUnmerged, isFalse);
    expect(pr.mergeSha, 'abc');
  });

  test('closeIssue and createLabel', () async {
    final p = FakeProcessRunner()
      ..on('gh issue close', const ProcResult(0))
      ..on('gh label create', const ProcResult(0));
    await gh(p).closeIssue(42);
    await gh(p).createLabel(factoryLabels.first);
    expect(p.lines, contains('gh issue close 42'));
    expect(p.lines, contains(
        'gh label create factory:idea --color c5def5 --description New idea, not yet researched --force'));
  });

  test('dry run records planned writes and performs none', () async {
    final p = FakeProcessRunner()
      ..on('gh issue view 42', ProcResult(0, issueJson()))
      ..on('gh pr list', const ProcResult(0, '[]'));
    final g = gh(p, dryRun: true);
    await g.upsertMarkedComment(42, 'status', 'x');
    await g.setLabels(42, const LabelDiff(['a'], []));
    await g.ensurePr(branch: 'b', title: 't', body: 'x');
    await g.closeIssue(42);
    expect(writes(p), 0);
    expect(g.plannedWrites, hasLength(4));
    expect(g.plannedWrites.first, startsWith('comment:status on #42'));
  });

  test('gh failure surfaces as GitHubException with stderr', () async {
    final p = FakeProcessRunner()..on('gh issue view 42', const ProcResult(1, '', 'HTTP 404'));
    expect(() => gh(p).issue(42), throwsA(isA<GitHubException>()
        .having((e) => e.toString(), 'text', contains('HTTP 404'))));
  });

  group('2026-10-02 additions', () {
    test('openIssues lists open issues with their labels', () async {
      final p = FakeProcessRunner()
        ..on('gh issue list', ProcResult(0, jsonEncode([
          {'number': 7, 'title': 'Idea', 'labels': [{'name': 'factory:idea'}]},
          {'number': 8, 'title': 'Bug', 'labels': <Object>[]},
        ])));
      final list = await gh(p).openIssues();
      expect(list.map((i) => i.number), [7, 8]);
      expect(list.first.labels, {'factory:idea'});
      expect(p.lines.single, 'gh issue list --state open --limit 200 --json number,title,labels');
    });

    test('createIssue posts title, body file and labels and returns the number', () async {
      final p = FakeProcessRunner()..on('gh issue create', const ProcResult(0, 'https://github.com/o/r/issues/91\n'));
      final n = await gh(p).createIssue(title: 'Regression on main', body: 'x', labels: ['a', 'b']);
      expect(n, 91);
      expect(p.lines.single, startsWith('gh issue create --title Regression on main --body-file '));
      expect(p.lines.single, endsWith('--label a,b'));
    });

    test('createIssue in dry-run writes nothing', () async {
      final p = FakeProcessRunner();
      final g = gh(p, dryRun: true);
      expect(await g.createIssue(title: 't', body: 'b', labels: []), 0);
      expect(p.calls, isEmpty);
      expect(g.plannedWrites.single, 'issue:create "t"');
    });

    test('workflowRuns filters by branch and commit and parses runs', () async {
      final p = FakeProcessRunner()
        ..on('gh run list', ProcResult(0, jsonEncode([
          {'databaseId': 555, 'number': 42, 'status': 'completed', 'conclusion': 'success',
           'headSha': 'abc', 'url': 'https://github.com/o/r/actions/runs/555'},
        ])));
      final runs = await gh(p).workflowRuns('deploy-to-dev.yml', branch: 'main', commit: 'abc', limit: 1);
      expect(runs.single.number, 42);
      expect(runs.single.succeeded, isTrue);
      expect(runs.single.inProgress, isFalse);
      expect(p.lines.single, 'gh run list --workflow deploy-to-dev.yml --limit 1 '
          '--json databaseId,number,status,conclusion,headSha,url --branch main --commit abc');
    });

    test('releases and merged PRs are parsed', () async {
      final p = FakeProcessRunner()
        ..on('gh release list', ProcResult(0, jsonEncode([
          {'tagName': 'v0.2.0+140', 'publishedAt': '2026-10-01T09:00:00Z'},
        ])))
        ..on('gh pr list', ProcResult(0, jsonEncode([
          {'number': 60, 'title': 'Per-store lists', 'headRefName': '022-per-store-lists',
           'mergedAt': '2026-10-02T10:00:00Z', 'mergeCommit': {'oid': 'm60'}},
        ])));
      final rel = await gh(p).releases();
      expect(rel.single.tag, 'v0.2.0+140');
      expect(rel.single.publishedAt, DateTime.utc(2026, 10, 1, 9));
      final prs = await gh(p).mergedPrs();
      expect(prs.single.mergeSha, 'm60');
      expect(prs.single.branch, '022-per-store-lists');
      expect(p.lines.last, 'gh pr list --state merged --base main --limit 100 '
          '--json number,title,headRefName,mergedAt,mergeCommit');
    });
  });
}