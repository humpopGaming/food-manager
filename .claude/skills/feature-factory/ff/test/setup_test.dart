import 'dart:io';

import 'package:ff/config.dart';
import 'package:ff/github.dart';
import 'package:ff/process.dart';
import 'package:ff/setup.dart';
import 'package:test/test.dart';

import 'fakes/fake_process.dart';

late Directory repo;
late Directory templates;

void touch(Directory d, String rel, [String content = '']) {
  final f = File('${d.path}/$rel');
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(content);
}

const flutterPubspec = 'name: app\ndependencies:\n  flutter:\n    sdk: flutter\n';

const deployToDev = '''
name: Deploy to Dev
on:
  push:
    branches: [main]
    paths-ignore: ['**.md', 'specs/**', 'docs/**']
  workflow_dispatch: {}
''';

FakeProcessRunner ghFake({String labels = '[{"name":"factory:idea"},{"name":"bug"}]'}) => FakeProcessRunner()
  ..on('gh label list', ProcResult(0, labels))
  ..on('gh label create', const ProcResult(0));

Future<SetupResult> run(FakeProcessRunner p, {bool write = false}) => runSetup(
      repoRoot: repo.path,
      templatesDir: templates.path,
      github: GhCliGitHub(p, repoRoot: repo.path, tempDir: Directory.systemTemp.path),
      write: write,
    );

void main() {
  setUp(() {
    final root = Directory.systemTemp.createTempSync('ff_setup_');
    repo = Directory('${root.path}/my-app')..createSync();
    templates = Directory('${root.path}/templates')..createSync();
    touch(templates, 'feature-idea.yml', 'name: Feature idea\n');
    touch(repo, 'app/pubspec.yaml', flutterPubspec);
    touch(repo, 'tools/some_pkg/pubspec.yaml', 'name: tool\n');
    touch(repo, 'app/.dart_tool/x/pubspec.yaml', flutterPubspec);
    touch(repo, '.specify/memory/constitution.md');
    touch(repo, 'DESIGN.md');
    touch(repo, 'App.slnx');
    touch(repo, '.github/workflows/deploy-to-dev.yml', deployToDev);
    touch(repo, '.github/workflows/promote-to-prod.yml', 'name: Promote to Prod\non:\n  workflow_dispatch: {}\n');
    touch(repo, '.github/workflows/deploy-stage.yml',
        'name: Deploy stage (shared by Deploy to Dev and Promote to Prod)\non:\n  workflow_call: {}\n');
    touch(repo, '.github/workflows/tests.yml', 'name: Tests\non: [pull_request]\n');
  });
  tearDown(() => repo.parent.deleteSync(recursive: true));

  test('drafts a config from what it can detect', () async {
    final r = await run(ghFake());
    final parsed = FactoryConfig.parse(r.draft);
    final keys = parsed.problems.map((p) => p.key).toSet();
    // Only the values that cannot be detected are left to fill in.
    expect(keys, {'device.avd', 'dev.api_base_url', 'release.prod_api_base_url',
        'backend.paths', 'local_api.start', 'local_api.health_url'});
    expect(parsed.problems.every((p) => p.message == 'not filled in'), isTrue);
    expect(r.todo, containsAll(['device.avd', 'dev.api_base_url', 'local_api.start']));
    expect(r.draft, contains('flutter_dir: app'));
    expect(r.draft, contains('worktrees_dir: ../my-app.worktrees'));
    expect(r.draft, contains('design_doc: DESIGN.md'));
    expect(r.draft, isNot(contains('release_checklist')));
    expect(r.draft, contains('dev_workflow: deploy-to-dev.yml'));
    expect(r.draft, contains('prod_workflow: promote-to-prod.yml'));
    expect(r.draft, contains('emulator_url: https://10.0.2.2:5001'));
    expect(r.draft, contains('dotnet test App.slnx'));
    expect(r.draft, isNot(contains('bump')));
  });

  test('dev_ignored_paths is copied from the dev workflow trigger', () async {
    final r = await run(ghFake());
    final c = FactoryConfig.parse(r.draft
        .replaceFirst('avd: TODO', 'avd: Pixel')
        .replaceFirst('api_base_url: TODO', 'api_base_url: https://dev')
        .replaceFirst('prod_api_base_url: TODO', 'prod_api_base_url: https://prod')
        .replaceFirst('paths: TODO', 'paths: [api/]')
        .replaceFirst('start: TODO', 'start: dotnet run')
        .replaceFirst('health_url: TODO', 'health_url: https://localhost:5001/health'));
    expect(c.problems, isEmpty);
    expect(c.config!.devIgnoredPaths, ['**.md', 'specs/**', 'docs/**']);
  });

  test('a filled-in draft validates cleanly', () async {
    final r = await run(ghFake());
    final filled = r.draft
        .replaceFirst('avd: TODO', 'avd: Pixel')
        .replaceFirst('api_base_url: TODO', 'api_base_url: https://dev')
        .replaceFirst('prod_api_base_url: TODO', 'prod_api_base_url: https://prod')
        .replaceFirst('paths: TODO', 'paths: [api/]')
        .replaceFirst('start: TODO', 'start: dotnet run')
        .replaceFirst('health_url: TODO', 'health_url: https://localhost:5001/health');
    expect(FactoryConfig.parse(filled).problems, isEmpty);
  });

  test('workflows are found by their name, not their file name', () async {
    File('${repo.path}/.github/workflows/deploy-to-dev.yml').renameSync('${repo.path}/.github/workflows/dev.yml');
    final r = await run(ghFake());
    expect(r.draft, contains('dev_workflow: dev.yml'));
  });

  test('without --write nothing is written or created', () async {
    final p = ghFake();
    final r = await run(p);
    expect(File('${repo.path}/$configPath').existsSync(), isFalse);
    expect(p.called('gh label create'), isFalse);
    expect(r.labelsToCreate, isNot(contains('factory:idea')));
    expect(r.labelsToCreate, contains('factory:blocked'));
  });

  test('--write writes the draft, the issue form and only the missing labels', () async {
    final p = ghFake();
    final r = await run(p, write: true);
    expect(File('${repo.path}/$configPath').readAsStringSync(), r.draft);
    expect(File('${repo.path}/.github/ISSUE_TEMPLATE/feature-idea.yml').readAsStringSync(),
        'name: Feature idea\n');
    expect(p.called('gh label create factory:idea'), isFalse);
    expect(p.lines.where((l) => l.startsWith('gh label create')), hasLength(12));
    expect(p.called('gh label create factory:main-regression'), isTrue);
    expect(p.called('gh label create factory:bug-triaged'), isTrue);
    expect(p.called('gh label create factory:bug-approved'), isTrue);
    expect(r.files, containsAll([configPath, '.github/ISSUE_TEMPLATE/feature-idea.yml']));
  });

  test('--write never overwrites an existing config or issue form', () async {
    touch(repo, configPath, 'schema: 1 # mine\n');
    touch(repo, '.github/ISSUE_TEMPLATE/feature-idea.yml', 'custom\n');
    final r = await run(ghFake(), write: true);
    expect(File('${repo.path}/$configPath').readAsStringSync(), 'schema: 1 # mine\n');
    expect(File('${repo.path}/.github/ISSUE_TEMPLATE/feature-idea.yml').readAsStringSync(), 'custom\n');
    expect(r.files, isEmpty);
  });

  test('repoName overrides the folder name (running from a worktree)', () async {
    final r = await runSetup(
      repoRoot: repo.path,
      templatesDir: templates.path,
      github: GhCliGitHub(ghFake(), repoRoot: repo.path),
      repoName: 'food-manager',
    );
    expect(r.draft, contains('name: food-manager'));
    expect(r.draft, contains('worktrees_dir: ../food-manager.worktrees'));
  });

  test('several matching workflows → TODO naming the candidates', () async {
    touch(repo, '.github/workflows/deploy-to-dev-2.yml', 'name: Deploy to Dev (old)\non: [push]\n');
    final r = await run(ghFake());
    expect(r.draft, contains('dev_workflow: TODO'));
    expect(r.todo, contains('release.dev_workflow (one of deploy-to-dev-2.yml, deploy-to-dev.yml)'));
  });

  test('no Flutter pubspec found leaves flutter_dir as TODO', () async {
    File('${repo.path}/app/pubspec.yaml').deleteSync();
    final r = await run(ghFake());
    expect(r.todo, contains('app.flutter_dir'));
  });
}
