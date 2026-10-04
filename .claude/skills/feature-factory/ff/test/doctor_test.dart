import 'dart:io';

import 'package:ff/config.dart';
import 'package:ff/doctor.dart';
import 'package:ff/labels.dart';
import 'package:ff/process.dart';
import 'package:test/test.dart';

import 'fakes/fake_process.dart';
import 'fixtures.dart';

late Directory repo;

void touch(String rel, [String content = '']) {
  final f = File('${repo.path}/$rel');
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(content);
}

/// A process fake where every check passes.
FakeProcessRunner healthy() {
  final names = factoryLabels.map((l) => '{"name":"${l.name}"}').join(',');
  return FakeProcessRunner()
    ..on('gh auth status', const ProcResult(0))
    ..on('emulator -list-avds', const ProcResult(0, 'Pixel_7\nFoodManager_API35\n'))
    ..on('which', const ProcResult(0, '/usr/bin/x'))
    ..on('gh label list', ProcResult(0, '[$names,{"name":"bug"}]'));
}

Future<List<String>> problems(FakeProcessRunner p) async {
  final c = FactoryConfig.parse(fullConfigYaml).config!;
  final r = await Doctor(repo.path, c, p, whichCmd: 'which').run();
  return r.problems.map((e) => e.toString()).toList();
}

void main() {
  setUp(() {
    repo = Directory.systemTemp.createTempSync('ff_doctor_');
    touch('src/FoodManager.Flutter/pubspec.yaml', 'name: app');
    touch('.specify/memory/constitution.md');
    touch('DESIGN.md');
    touch('RELEASE-CHECKLIST.md');
    touch('.github/workflows/deploy-to-dev.yml');
    touch('.github/workflows/promote-to-prod.yml');
    touch('.github/ISSUE_TEMPLATE/feature-idea.yml');
  });
  tearDown(() => repo.deleteSync(recursive: true));

  test('healthy setup has no problems', () async {
    expect(await problems(healthy()), isEmpty);
  });

  test('missing path is named by its config key', () async {
    File('${repo.path}/DESIGN.md').deleteSync();
    expect(await problems(healthy()), contains('app.design_doc: DESIGN.md does not exist'));
  });

  test('flutter_dir without pubspec.yaml is a problem', () async {
    File('${repo.path}/src/FoodManager.Flutter/pubspec.yaml').deleteSync();
    expect(await problems(healthy()),
        contains(startsWith('app.flutter_dir: src/FoodManager.Flutter has no pubspec.yaml')));
  });

  test('a missing device.local_files entry is caught before any run starts', () async {
    final yaml = fullConfigYaml.replaceFirst(
        'required_when_changed:', 'local_files:\n    - android/app/src/dev/google-services.json\n'
            '  required_when_changed:');
    final c = FactoryConfig.parse(yaml).config!;
    final r = await Doctor(repo.path, c, healthy(), whichCmd: 'which').run();
    expect(r.problems.map((e) => e.toString()),
        contains(startsWith('device.local_files: android/app/src/dev/google-services.json does not exist')));
  });

  test('device.local_files present in the checkout is not a problem', () async {
    touch('android/app/src/dev/google-services.json', '{}');
    final yaml = fullConfigYaml.replaceFirst(
        'required_when_changed:', 'local_files:\n    - android/app/src/dev/google-services.json\n'
            '  required_when_changed:');
    final c = FactoryConfig.parse(yaml).config!;
    final r = await Doctor(repo.path, c, healthy(), whichCmd: 'which').run();
    expect(r.problems, isEmpty);
  });

  test('gh not signed in', () async {
    final p = healthy()..on('gh auth status', const ProcResult(1));
    expect(await problems(p), contains('gh: not signed in — run gh auth login'));
  });

  test('AVD not found', () async {
    final p = healthy()..on('emulator -list-avds', const ProcResult(0, 'Pixel_7\n'));
    expect(await problems(p),
        contains('device.avd: FoodManager_API35 not found — run emulator -list-avds'));
  });

  test('AVD list tolerates CRLF output', () async {
    final p = healthy()..on('emulator -list-avds', const ProcResult(0, 'FoodManager_API35\r\n'));
    expect(await problems(p), isEmpty);
  });

  test('workflow file missing', () async {
    File('${repo.path}/.github/workflows/promote-to-prod.yml').deleteSync();
    expect(await problems(healthy()),
        contains(startsWith('release.prod_workflow: promote-to-prod.yml not found')));
  });

  test('the local API start command must be on PATH', () async {
    final p = healthy()..on('which dotnet', const ProcResult(1));
    expect(await problems(p),
        contains('local_api.start: dotnet not found on PATH — install it, or fix local_api.start'));
  });

  test('tool missing on PATH has an install hint', () async {
    final p = healthy()..on('which gitleaks', const ProcResult(1));
    expect(await problems(p), contains('gitleaks: not found on PATH — winget install gitleaks'));
  });

  test('every required tool is checked', () async {
    final p = healthy();
    await problems(p);
    for (final t in ['flutter', 'dart', 'adb', 'emulator', 'gitleaks', 'firecrawl', 'gh']) {
      expect(p.called('which $t'), isTrue, reason: t);
    }
  });

  test('missing labels listed together', () async {
    final p = healthy()..on('gh label list', const ProcResult(0, '[{"name":"factory:idea"}]'));
    final ps = await problems(p);
    expect(ps, contains(allOf(startsWith('labels: missing factory:research-done'),
        contains('factory:blocked'), endsWith('— run /feature-factory setup'))));
  });

  test('missing issue form', () async {
    File('${repo.path}/.github/ISSUE_TEMPLATE/feature-idea.yml').deleteSync();
    expect(await problems(healthy()),
        contains('issue form: .github/ISSUE_TEMPLATE/feature-idea.yml missing — run /feature-factory setup'));
  });

  test('report JSON carries ok and problems', () async {
    final c = FactoryConfig.parse(fullConfigYaml).config!;
    final r = await Doctor(repo.path, c, healthy(), whichCmd: 'which').run();
    expect(r.toJson(), {'ok': true, 'problems': <Object>[]});
  });
}
