import 'package:ff/config.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

List<String> problemsOf(String yaml) =>
    FactoryConfig.parse(yaml).problems.map((p) => p.toString()).toList();

void main() {
  test('parses the full example with no problems', () {
    final r = FactoryConfig.parse(fullConfigYaml);
    expect(r.problems, isEmpty);
    final c = r.config!;
    expect(c.flutterDir, 'src/FoodManager.Flutter');
    expect(c.worktreesDir, '../food-manager.worktrees');
    expect(c.avd, 'FoodManager_API35');
    expect(c.models['security'], 'opus');
    expect(c.fixLoopCap, 3);
    expect(c.stallRounds, 2);
    expect(c.staleAfter, const Duration(minutes: 120));
    expect(c.backendPaths, contains('infra/'));
    expect(c.designDoc, 'DESIGN.md');
  });

  test('unit commands keep cwd and when_changed', () {
    final c = FactoryConfig.parse(fullConfigYaml).config!;
    expect(c.unitTests, hasLength(2));
    expect(c.unitTests[0].cwd, 'src/FoodManager.Flutter');
    expect(c.unitTests[1].whenChanged, ['src/FoodManager.Api/', 'src/FoodManager.Shared/']);
    expect(c.coverage!.lcov, 'coverage/lcov.info');
  });

  test('unknown key suggests the closest valid key', () {
    final yaml = fullConfigYaml.replaceFirst('  review_code: sonnet', '  reviw_code: sonnet');
    expect(problemsOf(yaml),
        contains('models.reviw_code: unknown key — did you mean review_code?'));
  });

  test('missing required key is reported with its path', () {
    final yaml = fullConfigYaml.replaceFirst('  avd: FoodManager_API35\n', '');
    expect(problemsOf(yaml), contains(startsWith('device.avd: required')));
  });

  test('dev URL equal to prod URL is refused', () {
    final yaml = fullConfigYaml.replaceFirst(
        'https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com',
        'https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com');
    expect(problemsOf(yaml),
        contains(startsWith('dev.api_base_url: is the prod API — never allowed')));
  });

  test('model values are restricted', () {
    final yaml = fullConfigYaml.replaceFirst('  spec: opus', '  spec: gpt');
    expect(problemsOf(yaml), contains(startsWith('models.spec: must be one of opus, sonnet, haiku')));
  });

  test('TODO placeholders are reported as not filled in', () {
    final yaml = fullConfigYaml.replaceFirst('avd: FoodManager_API35', 'avd: TODO');
    expect(problemsOf(yaml), contains(startsWith('device.avd: not filled in')));
  });

  test('schema other than 1 is refused', () {
    final yaml = fullConfigYaml.replaceFirst('schema: 1', 'schema: 2');
    expect(problemsOf(yaml), contains(startsWith('schema: unsupported')));
  });

  test('invalid YAML is a problem, not a crash', () {
    expect(problemsOf('app: [unclosed'), contains(startsWith('config: invalid YAML')));
  });

  test('optional sections fall back to defaults', () {
    final yaml = fullConfigYaml
        .replaceFirst('research:\n  max_pages: 15\n', '')
        .replaceFirst('fix_loop:\n  cap: 3\n  stall_rounds: 2\n', '')
        .replaceFirst('locks:\n  stale_after_minutes: 120\n', '')
        .replaceFirst('gates:\n  approvers: []\n', '');
    final r = FactoryConfig.parse(yaml);
    expect(r.problems, isEmpty);
    expect(r.config!.maxPages, 15);
    expect(r.config!.fixLoopCap, 3);
    expect(r.config!.approvers, isEmpty);
  });

  test('substitute fills {branch} and {base}', () {
    expect(substitute('gh workflow run x --ref {branch}', branch: '022-a'),
        'gh workflow run x --ref 022-a');
    expect(substitute('gitleaks --log-opts={base}..HEAD', base: 'abc'),
        'gitleaks --log-opts=abc..HEAD');
  });

  test('Problem renders as key: message — fix', () {
    expect(const Problem('a.b', 'bad', 'do x').toString(), 'a.b: bad — do x');
    expect(const Problem('a.b', 'bad').toString(), 'a.b: bad');
  });
}
