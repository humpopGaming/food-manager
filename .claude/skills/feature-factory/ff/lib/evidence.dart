import 'dart:io';

import 'config.dart';
import 'process.dart';
import 'regression.dart';

const evidenceVariants = ['1.0-light', '1.0-dark', '2.0-light', '2.0-dark'];
const driverPath = 'test_driver/integration_test.dart';

class EvidenceResult {
  final bool available;
  final String? reason;
  final Map<String, String> variants; // variant → ok | failed
  final String? failure;
  EvidenceResult(this.available, this.reason, this.variants, this.failure);

  Map<String, Object?> toJson() => {'available': available, 'reason': reason, 'variants': variants, 'failure': failure};
}

/// Screenshots of the feature's own suite at 1× and 2× text, light and dark,
/// plus an accessibility-tree dump per checkpoint (research R9). Written by
/// the screenshot driver into `<outDir>/<variant>/`. Evidence problems are
/// reported, never a block on their own.
class EvidenceRunner {
  final FactoryConfig config;
  final ProcessRunner proc;
  final String flutterDir;
  final String outDir;
  EvidenceRunner({required this.config, required this.proc, required this.flutterDir, required this.outDir});

  String? _unavailable() {
    final pub = File('$flutterDir/pubspec.yaml');
    if (!pub.existsSync() || !RegExp(r'^\s+flutter_driver:', multiLine: true).hasMatch(pub.readAsStringSync())) {
      return 'flutter_driver is not a dev dependency in pubspec.yaml (flutter drive needs it)';
    }
    if (!File('$flutterDir/$driverPath').existsSync()) return '$driverPath (the screenshot driver) is missing';
    return null;
  }

  Future<void> _set(String serial, String fontScale, bool night) async {
    await proc.run('adb', ['-s', serial, 'shell', 'settings', 'put', 'system', 'font_scale', fontScale]);
    await proc.run('adb', ['-s', serial, 'shell', 'cmd', 'uimode', 'night', night ? 'yes' : 'no']);
  }

  Future<EvidenceResult> run({required String serial, required String target, required String url}) async {
    if (config.isProdUrl(url)) throw ProdUrlRefused(url);
    final missing = _unavailable();
    if (missing != null) return EvidenceResult(false, missing, const {}, null);

    final results = <String, String>{};
    String? firstFailure;
    try {
      for (final v in evidenceVariants) {
        final [scale, theme] = v.split('-');
        await _set(serial, scale, theme == 'dark');
        final r = await proc.run('flutter', [
          'drive', ...config.deviceTestArgs, '--driver=$driverPath', '--target=$target', '-d', serial,
          '--dart-define=API_BASE_URL=$url',
        ], cwd: flutterDir, environment: {'FF_EVIDENCE_DIR': '$outDir/$v', 'FF_DEVICE': serial});
        results[v] = r.ok ? 'ok' : 'failed';
        if (!r.ok) firstFailure ??= '$v: ${'${r.stdout}\n${r.stderr}'.trim()}';
      }
    } finally {
      await _set(serial, '1.0', false);
    }
    return EvidenceResult(true, null, results, firstFailure);
  }
}
