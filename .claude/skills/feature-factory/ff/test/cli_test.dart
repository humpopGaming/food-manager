import 'dart:convert';

import 'package:ff/cli.dart';
import 'package:ff/config.dart';
import 'package:ff/run_state.dart';
import 'package:test/test.dart';

import 'fakes/fake_clock.dart';
import 'fakes/fake_process.dart';

Cli cli() => Cli({
      'hello': Command('Say hello', (ctx, args) async => CliResult.ok({'hello': args['issue'], 'dry': ctx.dryRun}),
          configure: (p) => p.addOption('name')),
      'block': Command('Always blocked', (ctx, args) async => throw FfBlocked(Blocked(
          code: 'lock-held', reason: 'held by #43', nextAction: 'wait', since: DateTime.utc(2026)))),
      'config': Command('Config failure', (ctx, args) async =>
          throw ConfigProblems(const [Problem('device.avd', 'not found', 'run emulator -list-avds')])),
      'boom': Command('Bug', (ctx, args) async => throw StateError('kaboom')),
    });

CliContext ctx() => CliContext(repoRoot: '/repo', proc: FakeProcessRunner(), clock: FakeClock());

void main() {
  test('dispatches with global flags after the command and exits 0', () async {
    final r = await cli().run(['hello', '--issue', '42', '--dry-run', '--name', 'x'], ctx());
    expect(r.exitCode, 0);
    expect(r.json, {'hello': '42', 'dry': true});
  });

  test('output is exactly one JSON object', () async {
    final r = await cli().run(['hello'], ctx());
    expect(jsonDecode(r.output), isA<Map>());
    expect(r.output.trim().split('\n'), hasLength(1));
  });

  test('blocked → exit 2 with the block', () async {
    final r = await cli().run(['block'], ctx());
    expect(r.exitCode, 2);
    expect((r.json['blocked'] as Map)['code'], 'lock-held');
  });

  test('config problems → exit 3 with rendered problems', () async {
    final r = await cli().run(['config'], ctx());
    expect(r.exitCode, 3);
    expect(r.json['ok'], false);
    expect(r.json['problemLines'], ['device.avd: not found — run emulator -list-avds']);
  });

  test('unexpected error → exit 1 with error and stack', () async {
    final r = await cli().run(['boom'], ctx());
    expect(r.exitCode, 1);
    expect(r.json['error'], contains('kaboom'));
    expect(r.json['stack'], isA<String>());
  });

  test('unknown command → exit 1 listing commands', () async {
    final r = await cli().run(['nope'], ctx());
    expect(r.exitCode, 1);
    expect(r.json['error'], contains('unknown command "nope"'));
    expect(r.json['commands'], containsAll(['hello', 'block']));
  });

  test('bad option → exit 1 with usage error', () async {
    final r = await cli().run(['hello', '--wat'], ctx());
    expect(r.exitCode, 1);
    expect(r.json['error'], contains('wat'));
  });

  test('--repo-root overrides the context root', () async {
    late String seen;
    final c = Cli({
      'root': Command('r', (ctx, args) async {
        seen = ctx.repoRoot;
        return CliResult.ok({});
      }),
    });
    await c.run(['root', '--repo-root', '/other'], ctx());
    expect(seen, '/other');
  });

  test('intIssue parses --issue or fails with a usage error', () async {
    final c = Cli({
      'need': Command('n', (ctx, args) async => CliResult.ok({'issue': intIssue(args)})),
    });
    expect((await c.run(['need', '--issue', '7'], ctx())).json['issue'], 7);
    final bad = await c.run(['need'], ctx());
    expect(bad.exitCode, 1);
    expect(bad.json['error'], contains('--issue'));
  });
}
