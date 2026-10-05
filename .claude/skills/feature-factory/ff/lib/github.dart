import 'dart:convert';
import 'dart:io';

import 'labels.dart';
import 'process.dart';

String marker(String kind) => '<!-- feature-factory:$kind -->';

class GitHubException implements Exception {
  final String command;
  final String stderr;
  GitHubException(this.command, this.stderr);
  @override
  String toString() => 'gh failed: $command — ${stderr.trim()}';
}

class IssueComment {
  final int id;
  final String url;
  final String author;
  final String body;
  final DateTime createdAt;
  IssueComment(this.id, this.url, this.author, this.body, this.createdAt);
}

class Issue {
  final int number;
  final String title;
  final String body;
  final Set<String> labels;
  final bool open;
  final String author;
  final List<IssueComment> comments;
  Issue(this.number, this.title, this.body, this.labels, this.open, this.author, this.comments);
}

class RepoInfo {
  final String owner;
  final String url;
  RepoInfo(this.owner, this.url);
}

class PullRequest {
  final int number;
  final String state; // OPEN | CLOSED | MERGED
  final String? mergeSha;
  PullRequest(this.number, this.state, this.mergeSha);
  bool get merged => state == 'MERGED';
  bool get closedUnmerged => state == 'CLOSED';
}

class IssueSummary {
  final int number;
  final String title;
  final Set<String> labels;
  IssueSummary(this.number, this.title, this.labels);
}

class WorkflowRun {
  final int id;
  final int number;
  final String status; // queued | in_progress | completed | …
  final String conclusion; // success | failure | cancelled | '' while running
  final String headSha;
  final String url;
  WorkflowRun(this.id, this.number, this.status, this.conclusion, this.headSha, this.url);
  bool get inProgress => status != 'completed';
  bool get succeeded => status == 'completed' && conclusion == 'success';
}

class ReleaseInfo {
  final String tag;
  final DateTime publishedAt;
  ReleaseInfo(this.tag, this.publishedAt);
}

class MergedPr {
  final int number;
  final String title;
  final String branch;
  final DateTime mergedAt;
  final String? mergeSha;
  MergedPr(this.number, this.title, this.branch, this.mergedAt, this.mergeSha);
}

/// Every read and write the factory makes on GitHub. Writes are idempotent:
/// marked comments are edited in place, PRs are looked up by branch first.
abstract class GitHub {
  List<String> get plannedWrites;
  Future<Issue> issue(int n);
  Future<RepoInfo> repo();
  Future<int> upsertMarkedComment(int n, String kind, String body);
  Future<void> setLabels(int n, LabelDiff diff);
  Future<int?> prForBranch(String branch);
  Future<int> ensurePr({required String branch, required String title, required String body});
  Future<PullRequest> pr(int n);
  Future<void> closeIssue(int n);
  Future<void> addComment(int n, String body);
  Future<void> createLabel(FactoryLabel label);
  Future<Set<String>> labelNames();
  Future<List<IssueSummary>> openIssues();
  Future<int> createIssue({required String title, required String body, required List<String> labels});
  Future<List<WorkflowRun>> workflowRuns(String workflow, {String? branch, String? commit, int limit = 20});
  Future<List<ReleaseInfo>> releases();
  Future<List<MergedPr>> mergedPrs();
}

class GhCliGitHub implements GitHub {
  final ProcessRunner proc;
  final String repoRoot;
  final String tempDir;
  final bool dryRun;
  @override
  final plannedWrites = <String>[];

  GhCliGitHub(this.proc, {required this.repoRoot, String? tempDir, this.dryRun = false})
      : tempDir = tempDir ?? Directory.systemTemp.path;

  Future<String> _gh(List<String> args) async {
    final r = await proc.run('gh', args, cwd: repoRoot);
    if (!r.ok) throw GitHubException('gh ${args.join(' ')}', r.stderr.isEmpty ? r.stdout : r.stderr);
    return r.stdout;
  }

  String _bodyFile(String body) {
    final f = File('$tempDir/ff-body-${DateTime.now().microsecondsSinceEpoch}.md')..writeAsStringSync(body);
    return f.path;
  }

  static int _commentId(String url) => int.parse(RegExp(r'issuecomment-(\d+)').firstMatch(url)!.group(1)!);

  @override
  Future<Issue> issue(int n) async {
    final j = jsonDecode(await _gh(['issue', 'view', '$n', '--json', 'number,title,body,labels,comments,state,author']))
        as Map;
    return Issue(
      j['number'],
      j['title'],
      j['body'] ?? '',
      {for (final l in j['labels'] as List) (l as Map)['name'] as String},
      j['state'] == 'OPEN',
      ((j['author'] as Map?) ?? const {})['login'] ?? '',
      [
        for (final c in (j['comments'] as List? ?? const []))
          IssueComment(_commentId(c['url']), c['url'], ((c['author'] as Map?) ?? const {})['login'] ?? '',
              c['body'] ?? '', DateTime.parse(c['createdAt']).toUtc()),
      ],
    );
  }

  @override
  Future<RepoInfo> repo() async {
    final j = jsonDecode(await _gh(['repo', 'view', '--json', 'owner,url'])) as Map;
    return RepoInfo((j['owner'] as Map)['login'], j['url']);
  }

  @override
  Future<int> upsertMarkedComment(int n, String kind, String body) async {
    final m = marker(kind);
    final text = body.contains(m) ? body : '$m\n$body';
    final existing = (await issue(n)).comments.where((c) => c.body.contains(m)).firstOrNull;
    if (dryRun) {
      plannedWrites.add('comment:$kind on #$n (${existing == null ? 'post' : 'edit ${existing.id}'})');
      return existing?.id ?? 0;
    }
    final file = _bodyFile(text);
    try {
      if (existing != null) {
        await _gh(['api', '-X', 'PATCH', 'repos/{owner}/{repo}/issues/comments/${existing.id}', '-F', 'body=@$file']);
        return existing.id;
      }
      final out = jsonDecode(
          await _gh(['api', '-X', 'POST', 'repos/{owner}/{repo}/issues/$n/comments', '-F', 'body=@$file'])) as Map;
      return out['id'] as int;
    } finally {
      File(file).deleteSync();
    }
  }

  @override
  Future<void> setLabels(int n, LabelDiff diff) async {
    if (diff.isEmpty) return;
    final args = [
      'issue', 'edit', '$n',
      if (diff.add.isNotEmpty) ...['--add-label', diff.add.join(',')],
      if (diff.remove.isNotEmpty) ...['--remove-label', diff.remove.join(',')],
    ];
    if (dryRun) {
      plannedWrites.add('labels on #$n: +${diff.add.join(',')} -${diff.remove.join(',')}');
      return;
    }
    await _gh(args);
  }

  @override
  Future<int?> prForBranch(String branch) async {
    final list = jsonDecode(await _gh(['pr', 'list', '--head', branch, '--state', 'all', '--json', 'number,state']))
        as List;
    return list.isEmpty ? null : (list.first as Map)['number'] as int;
  }

  @override
  Future<int> ensurePr({required String branch, required String title, required String body}) async {
    final existing = await prForBranch(branch);
    if (existing != null) return existing;
    if (dryRun) {
      plannedWrites.add('pr:create $branch → main "$title"');
      return 0;
    }
    final file = _bodyFile(body);
    try {
      final url = (await _gh(['pr', 'create', '--head', branch, '--base', 'main', '--title', title, '--body-file', file]))
          .trim();
      return int.parse(url.split('/').last);
    } finally {
      File(file).deleteSync();
    }
  }

  @override
  Future<PullRequest> pr(int n) async {
    final j = jsonDecode(await _gh(['pr', 'view', '$n', '--json', 'number,state,mergedAt,mergeCommit'])) as Map;
    return PullRequest(j['number'], j['state'], (j['mergeCommit'] as Map?)?['oid']);
  }

  @override
  Future<void> addComment(int n, String body) async {
    if (dryRun) {
      plannedWrites.add('comment on #$n');
      return;
    }
    final file = _bodyFile(body);
    try {
      await _gh(['issue', 'comment', '$n', '--body-file', file]);
    } finally {
      File(file).deleteSync();
    }
  }

  @override
  Future<void> closeIssue(int n) async {
    if (dryRun) {
      plannedWrites.add('close #$n');
      return;
    }
    await _gh(['issue', 'close', '$n']);
  }

  @override
  Future<void> createLabel(FactoryLabel label) async {
    if (dryRun) {
      plannedWrites.add('label:create ${label.name}');
      return;
    }
    await _gh(['label', 'create', label.name, '--color', label.color, '--description', label.description, '--force']);
  }

  @override
  Future<Set<String>> labelNames() async {
    final list = jsonDecode(await _gh(['label', 'list', '--limit', '200', '--json', 'name'])) as List;
    return {for (final l in list) (l as Map)['name'] as String};
  }

  static Set<String> _labels(Map j) => {for (final l in (j['labels'] as List? ?? const [])) (l as Map)['name'] as String};

  @override
  Future<List<IssueSummary>> openIssues() async {
    final list = jsonDecode(await _gh(['issue', 'list', '--state', 'open', '--limit', '200', '--json', 'number,title,labels']))
        as List;
    return [for (final i in list.cast<Map>()) IssueSummary(i['number'], i['title'], _labels(i))];
  }

  @override
  Future<int> createIssue({required String title, required String body, required List<String> labels}) async {
    if (dryRun) {
      plannedWrites.add('issue:create "$title"');
      return 0;
    }
    final file = _bodyFile(body);
    try {
      final url = (await _gh([
        'issue', 'create', '--title', title, '--body-file', file,
        if (labels.isNotEmpty) ...['--label', labels.join(',')],
      ])).trim();
      return int.parse(url.split('/').last);
    } finally {
      File(file).deleteSync();
    }
  }

  @override
  Future<List<WorkflowRun>> workflowRuns(String workflow, {String? branch, String? commit, int limit = 20}) async {
    final list = jsonDecode(await _gh([
      'run', 'list', '--workflow', workflow, '--limit', '$limit',
      '--json', 'databaseId,number,status,conclusion,headSha,url',
      if (branch != null) ...['--branch', branch],
      if (commit != null) ...['--commit', commit],
    ])) as List;
    return [
      for (final r in list.cast<Map>())
        WorkflowRun(r['databaseId'], r['number'], '${r['status']}', '${r['conclusion'] ?? ''}', r['headSha'], r['url']),
    ];
  }

  @override
  Future<List<ReleaseInfo>> releases() async {
    final list = jsonDecode(await _gh(['release', 'list', '--limit', '30', '--json', 'tagName,publishedAt'])) as List;
    return [for (final r in list.cast<Map>()) ReleaseInfo(r['tagName'], DateTime.parse(r['publishedAt']).toUtc())];
  }

  @override
  Future<List<MergedPr>> mergedPrs() async {
    final list = jsonDecode(await _gh([
      'pr', 'list', '--state', 'merged', '--base', 'main', '--limit', '100',
      '--json', 'number,title,headRefName,mergedAt,mergeCommit',
    ])) as List;
    return [
      for (final p in list.cast<Map>())
        MergedPr(p['number'], p['title'], p['headRefName'], DateTime.parse(p['mergedAt']).toUtc(),
            (p['mergeCommit'] as Map?)?['oid']),
    ];
  }
}
