import 'dart:io';

import 'cli.dart';
import 'clock.dart';
import 'config.dart';
import 'process.dart';

const _pollEvery = Duration(seconds: 5);

class DeviceResult {
  final String? serial;
  final String? problem;
  DeviceResult.ready(this.serial) : problem = null;
  DeviceResult.failed(this.problem) : serial = null;
  Map<String, Object?> toJson() => {'serial': serial, 'problem': problem};
}

/// Finds the running emulator, or boots the configured AVD and waits for it.
/// A connected phone is never used: device runs are emulator-only.
class Device {
  final FactoryConfig config;
  final ProcessRunner proc;
  final Clock clock;
  final Delay delay;
  final String cwd;
  final String logFile;
  Device({required this.config, required this.proc, required this.clock, required this.delay, String? cwd,
      String? logFile})
      : cwd = cwd ?? Directory.current.path,
        logFile = logFile ?? '${Directory.systemTemp.path}/ff-emulator.log';

  /// `emulator-NNNN` serials in `adb devices` that are fully attached.
  Future<(List<String>?, String?)> _emulators() async {
    final r = await proc.run('adb', ['devices']);
    if (!r.ok) return (null, 'adb failed (${(r.stderr.isEmpty ? r.stdout : r.stderr).trim()})');
    final serials = [
      for (final line in r.stdout.split(RegExp(r'\r?\n')))
        if (RegExp(r'^(emulator-\d+)\s+device\s*$').firstMatch(line.trim()) case final m?) m.group(1)!,
    ];
    return (serials, null);
  }

  Future<bool> _booted(String serial) async {
    final r = await proc.run('adb', ['-s', serial, 'shell', 'getprop', 'sys.boot_completed']);
    return r.ok && r.stdout.trim() == '1';
  }

  Future<DeviceResult> ensure() async {
    var (serials, error) = await _emulators();
    if (error != null) return DeviceResult.failed(error);
    if (serials!.isNotEmpty && await _booted(serials.first)) return DeviceResult.ready(serials.first);

    if (serials.isEmpty) {
      await proc.startDetached(config.deviceBoot ?? 'emulator -avd ${config.avd}', cwd: cwd, logFile: logFile);
    }
    final timeout = config.deviceBootTimeout;
    final deadline = clock.now().add(timeout);
    while (clock.now().isBefore(deadline)) {
      await delay(_pollEvery);
      (serials, error) = await _emulators();
      if (error != null) return DeviceResult.failed(error);
      if (serials!.isNotEmpty && await _booted(serials.first)) return DeviceResult.ready(serials.first);
    }
    return DeviceResult.failed('the ${config.avd} emulator did not finish booting within ${timeout.inSeconds} s');
  }
}
