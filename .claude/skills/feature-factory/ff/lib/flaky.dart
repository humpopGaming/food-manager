import 'github.dart';
import 'labels.dart';

/// Marks a comment that records one more intermittent failure of an already-filed test.
const flakyOccurrenceMarker = '<!-- feature-factory:flaky-occurrence -->';

String flakyTitle(String suite, String test) => '[flaky] $suite › $test';

class FlakyReport {
  final int issue;
  final bool created;
  final int occurrences;
  FlakyReport(this.issue, {required this.created, required this.occurrences});
  Map<String, Object?> toJson() => {'issue': issue, 'created': created, 'occurrences': occurrences};
}

/// Files, or adds one more occurrence to, the issue for a test that failed and then passed
/// on a re-run. One open issue per test: its occurrence count shows which tests are worst.
/// [details] is the failure output and where it happened; the caller keeps it free of user data.
Future<FlakyReport> reportFlaky(
    {required GitHub gh, required String suite, required String test, required String details}) async {
  final title = flakyTitle(suite, test);
  final existing = (await gh.openIssues())
      .where((i) => i.labels.contains(flakyTestLabel) && i.title == title)
      .firstOrNull;
  if (existing == null) {
    final n = await gh.createIssue(
      title: title,
      labels: const [flakyTestLabel],
      body: 'Suite `$suite`, test `$test` failed and then passed on a re-run, so it is intermittent. '
          'It does not block PRs, but it needs fixing (waits, isolation, timing) — not skipping.\n\n'
          '## First occurrence\n\n$details\n',
    );
    return FlakyReport(n, created: true, occurrences: 1);
  }
  final prior = (await gh.issue(existing.number)).comments.where((c) => c.body.startsWith(flakyOccurrenceMarker)).length;
  final occurrences = prior + 2; // the issue body is occurrence 1
  await gh.addComment(existing.number, '$flakyOccurrenceMarker\n## Occurrence $occurrences\n\n$details\n');
  return FlakyReport(existing.number, created: false, occurrences: occurrences);
}
