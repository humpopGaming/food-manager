import 'dart:io';

import 'package:ff/config.dart';
import 'package:ff/device.dart';
import 'package:ff/process.dart';
import 'package:ff/regression.dart';
import 'package:ff/run_state.dart';
import 'package:test/test.dart';

import 'fakes/fake_clock.dart';
import 'fakes/fake_process.dart';
import 'fixtures.dart';

late Directory root;
late String flutterDir;
late FakeProcessRunner proc;
late FakeClock clock;

FactoryConfig get config => FactoryConfig.parse(fullConfigYaml).config!;

void suite(String name) => File('$flutterDir/integration_test/$name')
  ..createSync(recursive: true)
  ..writeAsStringSync('void main() {}');

RegressionRunner runner() => RegressionRunner(config: config, proc: proc, clock: clock, flutterDir: flutterDir);

RegressionRun fresh(String url) =>
    RegressionRun(target: 'pre-merge', sha: 'abc', url: url, suites: runner().discover(), startedAt: clock.now());

void main() {
  setUp(() {
    root = Directory.systemTemp.createTempSync('ff_reg_');
    flutterDir = '${root.path}/src/FoodManager.Flutter'.replaceAll(r'\', '/');
    suite('shopping_list_crud_test.dart');
    suite('alexa_voice_list_option_test.dart');
    suite('nested/sync_test.dart');
    File('$flutterDir/integration_test/README.md').writeAsStringSync('# not a suite');
    File('$flutterDir/integration_test/helpers.dart').writeAsStringSync('// not a suite');
    proc = FakeProcessRunner()..on('flutter test', const ProcResult(0, 'All tests passed!'));
    clock = FakeClock();
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('discovers every *_test.dart under device.suites, sorted, relative to the Flutter dir', () {
    expect(runner().discover(), [
      'integration_test/alexa_voice_list_option_test.dart',
      'integration_test/nested/sync_test.dart',
      'integration_test/shopping_list_crud_test.dart',
    ]);
  });

  test('runs each suite with the test args, the device and the API URL', () async {
    final run = fresh('https://10.0.2.2:5001');
    await runner().runAll(run, serial: 'emulator-5554');
    final cmds = proc.calls.where((c) => c.cmd == 'flutter').toList();
    expect(cmds, hasLength(3));
    expect(cmds.first.line,
        'flutter test --flavor dev integration_test/alexa_voice_list_option_test.dart -d emulator-5554 '
        '--dart-define=API_BASE_URL=https://10.0.2.2:5001');
    expect(cmds.every((c) => c.cwd == flutterDir), isTrue);
    expect(run.result, 'pass');
  });

  test('a failure in a suite unrelated to the change still fails the run, with its output', () async {
    proc.on('flutter test --flavor dev integration_test/nested/sync_test.dart',
        ProcResult(1, List.generate(50, (i) => 'out $i').join('\n'), 'Expected: 3\n  Actual: 2'));
    final run = fresh('u');
    await runner().runAll(run, serial: 'emulator-5554');
    expect(run.result, 'fail');
    final f = run.failed.single;
    expect(f.suite, 'integration_test/nested/sync_test.dart');
    expect(f.failure!.split('\n'), hasLength(40));
    expect(f.failure, endsWith('  Actual: 2'));
    expect(run.results, hasLength(3), reason: 'the other suites still run');
  });

  test('on a dev run, a suite listed in device.local_api_suites uses the local API, the rest use dev', () async {
    suite('needs_local_api_test.dart');
    final run = RegressionRun(
        target: 'dev', sha: 'abc', url: config.devApiBaseUrl, suites: runner().discover(), startedAt: clock.now());
    await runner().runAll(run, serial: 'emulator-5554');
    String urlOf(String s) => proc.lines.singleWhere((l) => l.contains(s)).split('API_BASE_URL=').last;
    expect(urlOf('needs_local_api_test'), config.localApiEmulatorUrl);
    expect(urlOf('shopping_list_crud_test'), config.devApiBaseUrl);
    expect(run.results['integration_test/needs_local_api_test.dart']!.url, config.localApiEmulatorUrl);
    expect(RegressionRun.fromJson(run.toJson()).results['integration_test/shopping_list_crud_test.dart']!.url,
        config.devApiBaseUrl);
    expect(run.results, hasLength(4), reason: 'no suite is skipped');
  });

  test('refuses to run against the prod API', () async {
    final run = fresh(config.prodApiBaseUrl);
    expect(() => runner().runAll(run, serial: 'emulator-5554'), throwsA(isA<ProdUrlRefused>()));
    expect(proc.calls, isEmpty);
  });

  test('resumes: suites that already have a result at this commit are not run again', () async {
    final run = fresh('u')
      ..record(SuiteResult('integration_test/alexa_voice_list_option_test.dart', passed: true, durationMs: 5));
    await runner().runAll(run, serial: 'emulator-5554');
    expect(proc.lines.where((l) => l.contains('alexa_voice')), isEmpty);
    expect(run.result, 'pass');
  });

  test('stops starting new suites once the time budget is used, leaving the rest', () async {
    proc.onRespond('flutter test', (_, __) {
      clock.advance(const Duration(minutes: 5));
      return const ProcResult(0);
    });
    final run = fresh('u');
    await runner().runAll(run, serial: 'emulator-5554', budget: const Duration(minutes: 8));
    expect(run.results, hasLength(2));
    expect(run.result, 'incomplete');
    expect(run.remaining, ['integration_test/shopping_list_crud_test.dart']);
  });

  test('records each suite as it finishes, so a timeout loses nothing', () async {
    final seen = <int>[];
    final run = fresh('u');
    await runner().runAll(run, serial: 'emulator-5554', onSuiteDone: () => seen.add(run.results.length));
    expect(seen, [1, 2, 3]);
  });

  group('device', () {
    Device device() => Device(config: config, proc: proc, clock: clock, delay: (d) async => clock.advance(d));

    test('uses the running emulator', () async {
      proc.on('adb devices', const ProcResult(0, 'List of devices attached\nemulator-5554\tdevice\n'));
      proc.on('adb -s emulator-5554 shell getprop sys.boot_completed', const ProcResult(0, '1\r\n'));
      final r = await device().ensure();
      expect(r.serial, 'emulator-5554');
      expect(proc.started, isEmpty);
    });

    test('ignores a connected phone; boots the AVD and waits for boot to complete', () async {
      var listed = 0;
      proc.onRespond('adb devices', (_, __) {
        listed++;
        return ProcResult(0, listed < 3
            ? 'List of devices attached\n3A1B2C\tdevice\n'
            : 'List of devices attached\n3A1B2C\tdevice\nemulator-5556\tdevice\n');
      });
      var booted = 0;
      proc.onRespond('adb -s emulator-5556 shell getprop', (_, __) => ProcResult(0, ++booted < 2 ? '' : '1'));
      final r = await device().ensure();
      expect(r.serial, 'emulator-5556');
      expect(proc.started.values.single, 'emulator -avd FoodManager_API35');
    });

    test('never comes up → a clear failure naming the AVD and the timeout', () async {
      proc.on('adb devices', const ProcResult(0, 'List of devices attached\n'));
      final r = await device().ensure();
      expect(r.serial, isNull);
      expect(r.problem, 'the FoodManager_API35 emulator did not finish booting within 300 s');
    });

    test('adb itself failing is reported as such', () async {
      proc.on('adb devices', const ProcResult(127, '', 'not found'));
      final r = await device().ensure();
      expect(r.problem, contains('adb failed'));
      expect(proc.started, isEmpty);
    });
  });
}
