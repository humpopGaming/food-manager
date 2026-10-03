import 'package:ff/process.dart';
import 'package:test/test.dart';

import 'fakes/fake_process.dart';

void main() {
  test('longest matching prefix wins and calls are recorded', () async {
    final p = FakeProcessRunner()
      ..on('gh', const ProcResult(1))
      ..on('gh issue view', const ProcResult(0, '{}'));
    final r = await p.run('gh', ['issue', 'view', '42']);
    expect(r.ok, isTrue);
    expect(p.called('gh issue view 42'), isTrue);
  });

  test('unscripted call fails with 127', () async {
    final r = await FakeProcessRunner().run('adb', ['devices']);
    expect(r.exitCode, 127);
  });
}
