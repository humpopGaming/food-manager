import 'package:ff/fix_loop.dart';
import 'package:ff/run_state.dart';
import 'package:test/test.dart';

Map<String, Object?> f(String summary,
        {String source = 'ux', String triage = 'fix-now', String? file = 'lib/a.dart', String? reason, String? followUp,
        String? sameAs, String? rule}) =>
    {
      'source': source, 'severity': 'high', 'summary': summary, 'file': file, 'triage': triage,
      'triageReason': reason, 'followUp': followUp, 'sameAs': sameAs, 'rule': rule,
    };

FindingsOutcome add(FixLoop loop, List<Map<String, Object?>> items) =>
    addFindings(loop, items, cap: 3, stallRounds: 2);

void main() {
  group('fingerprint', () {
    test('ignores line numbers, case and whitespace', () {
      expect(fingerprint('ux', null, 'lib/a.dart', 'Delete button at line 42 has no label'),
          fingerprint('ux', null, 'lib/a.dart', '  delete  button at line 57 has NO label.'));
    });
    test('differs by source, rule and file', () {
      final base = fingerprint('ux', null, 'lib/a.dart', 'x');
      expect(fingerprint('security', null, 'lib/a.dart', 'x'), isNot(base));
      expect(fingerprint('ux', 'contrast', 'lib/a.dart', 'x'), isNot(base));
      expect(fingerprint('ux', null, 'lib/b.dart', 'x'), isNot(base));
    });
  });

  test('findings need a round first', () {
    expect(() => add(FixLoop(), [f('x')]), throwsA(isA<FindingsError>()));
  });

  test('new findings are recorded in the current round; fix-now ones are returned', () {
    final loop = FixLoop(round: 1);
    final o = add(loop, [f('No label'), f('Use a const', triage: 'false-positive', reason: 'already const')]);
    expect(loop.findings, hasLength(2));
    expect(o.fixNow.map((x) => x.summary), ['No label']);
    expect(o.stalled, isEmpty);
    expect(o.capped, isFalse);
  });

  test('the same finding seen in two rounds stalls', () {
    final loop = FixLoop(round: 1);
    add(loop, [f('No label at line 3')]);
    loop.round = 2;
    final o = add(loop, [f('No label at line 9')]);
    expect(loop.findings, hasLength(1));
    expect(loop.findings.single.seenInRounds, [1, 2]);
    expect(o.stalled.single.summary, 'No label at line 9');
  });

  test('sameAs counts a reworded finding against the original', () {
    final loop = FixLoop(round: 1);
    add(loop, [f('No label')]);
    final original = loop.findings.single.fingerprint;
    loop.round = 2;
    final o = add(loop, [f('Missing semantics on delete', sameAs: original)]);
    expect(loop.findings, hasLength(1));
    expect(o.stalled, hasLength(1));
  });

  test('sameAs must name a known finding', () {
    expect(() => add(FixLoop(round: 1), [f('x', sameAs: 'nope')]), throwsA(isA<FindingsError>()));
  });

  test('a fix-now finding not seen again is resolved', () {
    final loop = FixLoop(round: 1);
    add(loop, [f('No label')]);
    loop.round = 2;
    final o = add(loop, []);
    expect(o.fixNow, isEmpty);
    expect(o.stalled, isEmpty);
  });

  test('round == cap with fix-now left → capped, leftovers returned', () {
    final loop = FixLoop(round: 3);
    final o = add(loop, [f('New thing')]);
    expect(o.capped, isTrue);
    expect(o.fixNow.single.summary, 'New thing');
  });

  test('out-of-scope needs a follow-up; false-positive needs a reason', () {
    expect(() => add(FixLoop(round: 1), [f('x', triage: 'out-of-scope')]), throwsA(isA<FindingsError>()));
    expect(() => add(FixLoop(round: 1), [f('x', triage: 'false-positive')]), throwsA(isA<FindingsError>()));
    expect(() => add(FixLoop(round: 1), [f('x', triage: 'later')]), throwsA(isA<FindingsError>()));
  });

  test('a failing test is always fix-now — never out of scope or a false positive', () {
    expect(
        () => add(FixLoop(round: 1),
            [f('sync_test fails', source: 'tests', triage: 'false-positive', reason: 'flaky')]),
        throwsA(isA<FindingsError>().having((e) => e.message, 'message', contains('fix-now'))));
    final o = add(FixLoop(round: 1), [f('sync_test fails', source: 'tests')]);
    expect(o.fixNow, hasLength(1));
  });

  test('a validation error leaves the loop unchanged', () {
    final loop = FixLoop(round: 1);
    expect(() => add(loop, [f('ok'), f('bad', triage: 'false-positive')]), throwsA(isA<FindingsError>()));
    expect(loop.findings, isEmpty);
  });
}
