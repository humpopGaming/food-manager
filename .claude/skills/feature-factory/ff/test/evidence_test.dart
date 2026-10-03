import 'dart:io';

import 'package:ff/config.dart';
import 'package:ff/evidence.dart';
import 'package:ff/process.dart';
import 'package:ff/regression.dart';
import 'package:test/test.dart';

import 'fakes/fake_process.dart';
import 'fixtures.dart';

late Directory root;
late String flutterDir;
late FakeProcessRunner proc;
FactoryConfig get config => FactoryConfig.parse(fullConfigYaml).config!;

EvidenceRunner runner() =>
    EvidenceRunner(config: config, proc: proc, flutterDir: flutterDir, outDir: '${root.path}/evidence');

const pubspec = 'dev_dependencies:\n  integration_test:\n    sdk: flutter\n  flutter_driver:\n    sdk: flutter\n';

void main() {
  setUp(() {
    root = Directory.systemTemp.createTempSync('ff_ev_');
    flutterDir = '${root.path}/app';
    File('$flutterDir/pubspec.yaml')
      ..createSync(recursive: true)
      ..writeAsStringSync(pubspec);
    File('$flutterDir/test_driver/integration_test.dart').createSync(recursive: true);
    proc = FakeProcessRunner()
      ..on('adb', const ProcResult(0))
      ..on('flutter drive', const ProcResult(0));
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<EvidenceResult> go({String url = 'https://10.0.2.2:5001'}) =>
      runner().run(serial: 'emulator-5554', target: 'integration_test/per_store_lists_test.dart', url: url);

  test('four variants: font scale and night mode set before each drive, reset after', () async {
    final r = await go();
    expect(r.variants.keys, ['1.0-light', '1.0-dark', '2.0-light', '2.0-dark']);
    expect(r.variants.values.every((v) => v == 'ok'), isTrue);
    final l = proc.lines.toList();
    expect(l.take(3), [
      'adb -s emulator-5554 shell settings put system font_scale 1.0',
      'adb -s emulator-5554 shell cmd uimode night no',
      'flutter drive --flavor dev --driver=test_driver/integration_test.dart '
          '--target=integration_test/per_store_lists_test.dart -d emulator-5554 '
          '--dart-define=API_BASE_URL=https://10.0.2.2:5001',
    ]);
    expect(l, contains('adb -s emulator-5554 shell cmd uimode night yes'));
    expect(l, contains('adb -s emulator-5554 shell settings put system font_scale 2.0'));
    expect(l.skip(l.length - 2), [
      'adb -s emulator-5554 shell settings put system font_scale 1.0',
      'adb -s emulator-5554 shell cmd uimode night no',
    ]);
  });

  test('the driver learns where to write screenshots and which device to dump', () async {
    await go();
    final drives = proc.calls.where((c) => c.cmd == 'flutter').toList();
    expect(drives.first.environment, {
      'FF_EVIDENCE_DIR': '${root.path}/evidence/1.0-light',
      'FF_DEVICE': 'emulator-5554',
    });
    expect(drives.first.cwd, flutterDir);
  });

  test('a failing variant is recorded and the settings are still reset', () async {
    proc.onRespond('flutter drive', (_, __) => const ProcResult(1, 'boom'));
    final r = await go();
    expect(r.variants.values.toSet(), {'failed'});
    expect(r.failure, contains('boom'));
    expect(proc.lines.last, 'adb -s emulator-5554 shell cmd uimode night no');
  });

  test('no flutter_driver in pubspec → not available, nothing run (evidence never blocks)', () async {
    File('$flutterDir/pubspec.yaml').writeAsStringSync('dev_dependencies:\n  integration_test:\n    sdk: flutter\n');
    final r = await go();
    expect(r.available, isFalse);
    expect(r.reason, contains('flutter_driver'));
    expect(proc.calls, isEmpty);
  });

  test('no screenshot driver → not available', () async {
    File('$flutterDir/test_driver/integration_test.dart').deleteSync();
    final r = await go();
    expect(r.available, isFalse);
    expect(r.reason, contains('test_driver/integration_test.dart'));
  });

  test('refuses the prod API', () async {
    expect(() => go(url: config.prodApiBaseUrl), throwsA(isA<ProdUrlRefused>()));
    expect(proc.calls, isEmpty);
  });
}
