import 'package:ff/github.dart';
import 'package:ff/labels.dart';

/// In-memory GitHub for command tests. Records writes for assertions.
class FakeGitHub implements GitHub {
  final issues = <int, Issue>{};
  final prs = <int, PullRequest>{};
  final prBranches = <String, int>{};
  final labels = <String>{'bug'};
  final writes = <String>[];
  var _nextId = 1000;
  String owner = 'tony';

  @override
  final plannedWrites = <String>[];

  void addIssue(int n, String title, {Set<String> labels = const {'factory:idea'}}) =>
      issues[n] = Issue(n, title, '', {...labels}, true, owner, []);

  IssueComment comment(int n, String body, {String? by, DateTime? at}) {
    final i = issues[n]!;
    final id = _nextId++;
    final c = IssueComment(id, 'https://github.com/o/r/issues/$n#issuecomment-$id', by ?? owner, body,
        at ?? DateTime.utc(2030));
    issues[n] = Issue(i.number, i.title, i.body, i.labels, i.open, i.author, [...i.comments, c]);
    return c;
  }

  List<IssueComment> marked(int n, String kind) =>
      issues[n]!.comments.where((c) => c.body.contains(marker(kind))).toList();

  @override
  Future<Issue> issue(int n) async => issues[n]!;

  @override
  Future<RepoInfo> repo() async => RepoInfo(owner, 'https://github.com/o/r');

  @override
  Future<int> upsertMarkedComment(int n, String kind, String body) async {
    final m = marker(kind);
    final text = body.contains(m) ? body : '$m\n$body';
    final i = issues[n]!;
    final existing = i.comments.where((c) => c.body.contains(m)).firstOrNull;
    if (existing == null) {
      writes.add('post:$kind:#$n');
      return comment(n, text, at: DateTime.utc(2020)).id;
    }
    writes.add('edit:$kind:#$n');
    issues[n] = Issue(i.number, i.title, i.body, i.labels, i.open, i.author, [
      for (final c in i.comments)
        c.id == existing.id ? IssueComment(c.id, c.url, c.author, text, c.createdAt) : c,
    ]);
    return existing.id;
  }

  @override
  Future<void> setLabels(int n, LabelDiff diff) async {
    if (diff.isEmpty) return;
    final i = issues[n]!;
    writes.add('labels:#$n');
    issues[n] = Issue(i.number, i.title, i.body, {...i.labels.difference(diff.remove.toSet()), ...diff.add},
        i.open, i.author, i.comments);
  }

  @override
  Future<int?> prForBranch(String branch) async => prBranches[branch];

  @override
  Future<int> ensurePr({required String branch, required String title, required String body}) async {
    final existing = prBranches[branch];
    if (existing != null) return existing;
    final n = 500 + prBranches.length;
    prBranches[branch] = n;
    prs[n] = PullRequest(n, 'OPEN', null);
    issues[n] = Issue(n, title, body, {}, true, owner, []);
    writes.add('pr:$branch');
    return n;
  }

  @override
  Future<PullRequest> pr(int n) async => prs[n]!;

  @override
  Future<void> closeIssue(int n) async {
    final i = issues[n]!;
    writes.add('close:#$n');
    issues[n] = Issue(i.number, i.title, i.body, i.labels, false, i.author, i.comments);
  }

  @override
  Future<void> addComment(int n, String body) async {
    writes.add('comment:#$n');
    comment(n, body, at: DateTime.utc(2020));
  }

  @override
  Future<void> createLabel(FactoryLabel label) async => labels.add(label.name);

  @override
  Future<Set<String>> labelNames() async => labels;

  @override
  Future<List<IssueSummary>> openIssues() async => [
        for (final i in issues.values)
          if (i.open && !prs.containsKey(i.number)) IssueSummary(i.number, i.title, i.labels),
      ];

  var _nextIssue = 90;

  @override
  Future<int> createIssue({required String title, required String body, required List<String> labels}) async {
    final n = _nextIssue++;
    issues[n] = Issue(n, title, body, {...labels}, true, owner, []);
    writes.add('issue:$title');
    return n;
  }

  /// Scripted workflow runs, newest first, keyed by workflow file.
  final runs = <String, List<WorkflowRun>>{};

  @override
  Future<List<WorkflowRun>> workflowRuns(String workflow, {String? branch, String? commit, int limit = 20}) async =>
      [...(runs[workflow] ?? const <WorkflowRun>[]).where((r) => commit == null || r.headSha == commit)]
          .take(limit)
          .toList();

  final releaseList = <ReleaseInfo>[];
  final merged = <MergedPr>[];

  @override
  Future<List<ReleaseInfo>> releases() async => releaseList;

  @override
  Future<List<MergedPr>> mergedPrs() async => merged;
}
