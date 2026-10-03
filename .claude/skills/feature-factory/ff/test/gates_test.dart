import 'package:ff/gates.dart';
import 'package:ff/github.dart';
import 'package:test/test.dart';

final gateAt = DateTime.utc(2026, 10, 1, 12);
var _id = 100;

IssueComment c(String body, {String by = 'tony', int minutesAfter = 5}) {
  final id = _id++;
  return IssueComment(id, 'https://x#issuecomment-$id', by, body, gateAt.add(Duration(minutes: minutesAfter)));
}

GateRead read(List<IssueComment> cs, {Set<int> actedOn = const {}}) =>
    readGate(comments: cs, since: gateAt, approvers: {'tony'}, actedOn: actedOn);

void main() {
  test('no command → none', () {
    expect(read([c('looks interesting')]).decision, 'none');
  });

  test('/go with and without notes, case-insensitive, leading whitespace', () {
    expect(read([c('/go')]).decision, 'go');
    final r = read([c('  /GO focus on offline')]);
    expect(r.decision, 'go');
    expect(r.notes, 'focus on offline');
  });

  test('/revise and /drop need text', () {
    final r = read([c('/revise')]);
    expect(r.decision, 'none');
    expect(r.rejected, contains(startsWith('/revise needs feedback')));
    expect(read([c('/drop')]).rejected, contains(startsWith('/drop needs a reason')));
    expect(read([c('/revise make it smaller')]).notes, 'make it smaller');
    expect(read([c('/drop not worth it')]).decision, 'drop');
  });

  test('only comments after the gate count', () {
    expect(read([c('/go', minutesAfter: -10)]).decision, 'none');
  });

  test('only approvers count; others are reported as ignored', () {
    final r = read([c('/go', by: 'stranger')]);
    expect(r.decision, 'none');
    expect(r.ignored.single.author, 'stranger');
  });

  test('latest valid command wins', () {
    final r = read([c('/go', minutesAfter: 1), c('/revise smaller please', minutesAfter: 2)]);
    expect(r.decision, 'revise');
    expect(r.notes, 'smaller please');
  });

  test('an acted-on comment is never acted on again', () {
    final go = c('/go');
    expect(read([go], actedOn: {go.id}).decision, 'none');
  });

  test('extra lines are appended to the notes', () {
    final r = read([c('/go keep it small\nAlso: offline first.\n\n- no accounts')]);
    expect(r.notes, 'keep it small\nAlso: offline first.\n\n- no accounts');
  });

  test('a command must be the whole first word', () {
    expect(read([c('/gopher')]).decision, 'none');
    expect(read([c('I think /go')]).decision, 'none');
  });

  test('result exposes the comment for the audit trail', () {
    final go = c('/go');
    final r = read([go]);
    expect(r.comment!.id, go.id);
    expect(r.toJson()['commentUrl'], go.url);
  });
}
