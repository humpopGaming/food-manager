import 'github.dart';

final _command = RegExp(r'^/(go|revise|drop)(?:\s+(.*))?$', caseSensitive: false);

class GateRead {
  final String decision; // go | revise | drop | none
  final String notes;
  final IssueComment? comment;
  final List<IssueComment> ignored;
  final List<String> rejected;
  GateRead(this.decision, this.notes, this.comment, this.ignored, this.rejected);

  Map<String, Object?> toJson() => {
        'decision': decision,
        'notes': notes,
        'commentId': comment?.id,
        'commentUrl': comment?.url,
        'author': comment?.author,
        'ignored': [...ignored.map((c) => {'author': c.author, 'url': c.url})],
        'rejected': rejected,
      };
}

/// Reads the maintainer's decision at a gate (contracts/github-surface.md):
/// the first line of a comment by an approver, posted after the gate,
/// not already acted on. The most recent valid command wins.
GateRead readGate({
  required List<IssueComment> comments,
  required DateTime since,
  required Set<String> approvers,
  required Set<int> actedOn,
}) {
  final ignored = <IssueComment>[];
  final rejected = <String>[];
  IssueComment? chosen;
  String decision = 'none';
  var notes = '';

  final ordered = [...comments]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  for (final c in ordered) {
    if (!c.createdAt.isAfter(since) || actedOn.contains(c.id)) continue;
    final lines = c.body.replaceAll('\r\n', '\n').split('\n');
    final m = _command.firstMatch(lines.first.trim());
    if (m == null) continue;
    if (!approvers.contains(c.author)) {
      ignored.add(c);
      continue;
    }
    final cmd = m.group(1)!.toLowerCase();
    final rest = [(m.group(2) ?? '').trim(), ...lines.skip(1)].join('\n').trim();
    if (cmd == 'revise' && (m.group(2) ?? '').trim().isEmpty) {
      rejected.add('/revise needs feedback after it (${c.url})');
      continue;
    }
    if (cmd == 'drop' && (m.group(2) ?? '').trim().isEmpty) {
      rejected.add('/drop needs a reason after it (${c.url})');
      continue;
    }
    chosen = c;
    decision = cmd;
    notes = rest;
  }
  return GateRead(decision, notes, chosen, ignored, rejected);
}
