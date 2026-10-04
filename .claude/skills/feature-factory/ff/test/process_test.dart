import 'dart:io';

import 'package:ff/process.dart';
import 'package:test/test.dart';

/// Real (not faked) `SystemProcessRunner` coverage — found live 2026-10-03: `startDetached`
/// silently produced an empty log and no working redirection on Windows (a double-quoting
/// bug between Dart's own argv-escaping and the manually embedded `>> "<logFile>"` quotes).
/// A fake `ProcessRunner` can't catch that class of bug, so this spawns a real process.
void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('ff_process_'));
  tearDown(() => root.deleteSync(recursive: true));

  test('startDetached actually creates the log file and writes the command\'s output to it',
      () async {
    final logFile = '${root.path}/out.log';
    final proc = const SystemProcessRunner();
    final cmd = Platform.isWindows ? 'echo hello-from-detached' : 'echo hello-from-detached';
    final pid = await proc.startDetached(cmd, cwd: root.path, logFile: logFile);
    expect(pid, greaterThan(0));

    // The detached process (and, on Windows, the batch script launching it) needs a moment
    // to actually run and flush its output.
    String content = '';
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final f = File(logFile);
      if (f.existsSync()) {
        content = f.readAsStringSync();
        if (content.contains('hello-from-detached')) break;
      }
    }
    expect(content, contains('hello-from-detached'),
        reason: 'the log file should contain the command\'s stdout — if empty, the shell '
            'redirection into logFile is broken (this is exactly the Windows cmd.exe '
            'double-quoting bug this test was added to catch)');
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('adb resolves without the caller exporting the Android SDK to PATH, when it is installed locally', () async {
    if (androidSdkDirs().isEmpty) {
      markTestSkipped('no Android SDK found via ANDROID_HOME/ANDROID_SDK_ROOT/%LOCALAPPDATA%\\Android\\Sdk '
          'on this machine — nothing to verify here');
      return;
    }
    // Deliberately not exporting the SDK to this test process's own PATH first — the point
    // is that `SystemProcessRunner` adds it to the *subprocess*'s PATH itself (found live
    // 2026-10-04: every ff invocation needed a manual PATH export each session before this).
    final r = await const SystemProcessRunner().run('adb', ['version']);
    expect(r.ok, isTrue,
        reason: 'ff should auto-add the SDK\'s platform-tools dir to the subprocess PATH even when '
            'this test process\'s own PATH does not have it');
  });

  test('kill stops a real process', () async {
    final proc = const SystemProcessRunner();
    final logFile = '${root.path}/sleep.log';
    final cmd = Platform.isWindows
        ? 'ping -n 30 127.0.0.1 >nul'
        : 'sleep 30';
    final pid = await proc.startDetached(cmd, cwd: root.path, logFile: logFile);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final killed = await proc.kill(pid);
    expect(killed, isTrue);
  }, timeout: const Timeout(Duration(seconds: 15)));
}
