// Screenshot-capable driver for Feature Factory evidence (copied to
// test_driver/integration_test.dart by the code stage). `ff evidence` runs
// `flutter drive` with FF_EVIDENCE_DIR (where PNGs go) and FF_DEVICE (the
// emulator serial, for the accessibility-tree dump at each checkpoint).
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final dir = Platform.environment['FF_EVIDENCE_DIR'] ?? 'build/evidence';
  final device = Platform.environment['FF_DEVICE'];
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes, [Map<String, Object?>? args]) async {
      File('$dir/$name.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes);
      if (device != null) {
        await Process.run('adb', ['-s', device, 'shell', 'uiautomator', 'dump', '/sdcard/ff-ui.xml']);
        final xml = await Process.run('adb', ['-s', device, 'exec-out', 'cat', '/sdcard/ff-ui.xml']);
        if (xml.exitCode == 0) File('$dir/$name.a11y.xml').writeAsStringSync('${xml.stdout}');
      }
      return true;
    },
  );
}
