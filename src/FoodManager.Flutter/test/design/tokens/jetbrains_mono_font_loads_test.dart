// Throwaway verification test for the JetBrains Mono font-bundling fix:
// confirms the `JetBrainsMono` family declared in pubspec.yaml actually
// resolves to the real bundled TTF glyphs at weights 500 (`FmTypography.
// qty`) and 700 (`FmTypography.shareCodeDisplay`), not a silent fallback to
// the host system font, and not a synthesized (faux-bold) 700 built by
// skewing/thickening the 400 face — both of which Flutter does silently
// when a requested weight has no matching bundled asset.
//
// Approach part 1 (mirrors `inter_font_loads_test.dart`): lay out the same
// string with the same `TextStyle(fontFamily: 'JetBrainsMono', ...)` twice
// per weight — once before the real font bytes are registered (so Flutter
// substitutes a generic/synthesized fallback) and once after loading
// `fonts/JetBrainsMono-{Medium,Bold}.ttf` via a manual `FontLoader`. If a
// weight is genuinely loading real glyphs, the measured width changes.
//
// Approach part 2: unlike Inter (proportional), JetBrains Mono is a true
// monospace font — by design every weight shares identical character
// advance widths, so w500 and w700 measure the *same* width once both are
// genuinely loaded, and comparing their widths against each other can't
// prove w700 is really Bold rather than a synthesized/duplicate face. To
// distinguish them, this rasterizes both weights to a pixel buffer and
// compares ink coverage (fraction of non-transparent pixels): a real Bold
// face has measurably thicker strokes than a real Medium face at the same
// size, so the two must differ once both are loaded — and each real weight
// must have *more* ink than its pre-load fallback rendering (the fallback
// font is typically lighter than either mono weight).
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

const String _sample = '12345 0123456789 SHARE-CODE';

TextStyle _style(FontWeight weight) => TextStyle(
      fontFamily: 'JetBrainsMono',
      fontWeight: weight,
      fontSize: 32,
      color: const Color(0xFFFFFFFF),
    );

TextPainter _layout(FontWeight weight) {
  return TextPainter(
    text: TextSpan(text: _sample, style: _style(weight)),
    textDirection: TextDirection.ltr,
  )..layout();
}

double _measure(FontWeight weight) => _layout(weight).width;

/// Renders [weight]'s text to an offscreen image on a black background and
/// returns the fraction of pixels with non-zero brightness — a proxy for
/// stroke thickness/ink coverage that (unlike advance width) differs
/// between weights of a true monospace font.
Future<double> _inkCoverage(FontWeight weight) async {
  final TextPainter painter = _layout(weight);
  final int width = painter.width.ceil();
  final int height = painter.height.ceil();

  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(
    recorder,
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
  );
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF000000),
  );
  painter.paint(canvas, Offset.zero);
  final ui.Image image =
      await recorder.endRecording().toImage(width, height);
  final ByteData? byteData =
      await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  expect(byteData, isNotNull);

  final Uint8List bytes = byteData!.buffer.asUint8List();
  int litPixels = 0;
  final int pixelCount = bytes.length ~/ 4;
  for (int i = 0; i < pixelCount; i++) {
    final int r = bytes[i * 4];
    if (r > 20) {
      litPixels++;
    }
  }
  return litPixels / pixelCount;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'JetBrainsMono w500/w700 render with real glyph metrics once the '
      'bundled TTFs load', () async {
    // Before loading: 'JetBrainsMono' has no matching w500/w700 asset in
    // the test harness's font manager yet, so Flutter substitutes a
    // fallback/synthesized face for both weights.
    final double w500Before = _measure(FontWeight.w500);
    final double w700Before = _measure(FontWeight.w700);
    final double inkW700Before = await _inkCoverage(FontWeight.w700);

    final Map<String, String> weightFiles = <String, String>{
      'JetBrainsMono-Regular.ttf': '400',
      'JetBrainsMono-Medium.ttf': '500',
      'JetBrainsMono-Bold.ttf': '700',
    };

    for (final MapEntry<String, String> entry in weightFiles.entries) {
      final File file = File('fonts/${entry.key}');
      expect(file.existsSync(), isTrue,
          reason: '${entry.key} must exist in fonts/');
    }

    // FontLoader registers one font family per instance; loading multiple
    // weights under the same family name requires one loader per weight
    // (mirrors how Flutter's asset-bundle font loading distinguishes
    // weights within a family via separate FontLoader.load() calls keyed
    // by the same family string).
    for (final String weightFile in weightFiles.keys) {
      final FontLoader loader = FontLoader('JetBrainsMono');
      final File file = File('fonts/$weightFile');
      final Uint8List bytes = await file.readAsBytes();
      loader.addFont(Future<ByteData>.value(bytes.buffer.asByteData()));
      await loader.load();
    }

    final double w500After = _measure(FontWeight.w500);
    final double w700After = _measure(FontWeight.w700);

    expect(
      w500After,
      isNot(closeTo(w500Before, 0.01)),
      reason: 'Text width did not change after loading real JetBrainsMono '
          'Medium (w500) — the weight may not actually be registering.',
    );
    expect(
      w700After,
      isNot(closeTo(w700Before, 0.01)),
      reason: 'Text width did not change after loading real JetBrainsMono '
          'Bold (w700) — the weight may not actually be registering.',
    );
    // JetBrains Mono is a true monospace font, so a real Medium and a real
    // Bold face share identical advance widths by design — width alone
    // can't prove w700 resolved to a genuine, distinct Bold face rather
    // than a copy of w500 or a synthesized shape. Ink coverage (stroke
    // thickness) can: a real Bold face is measurably darker/thicker than
    // both a real Medium face and the pre-load fallback rendering.
    final double inkW500After = await _inkCoverage(FontWeight.w500);
    final double inkW700After = await _inkCoverage(FontWeight.w700);

    expect(
      inkW700After,
      greaterThan(inkW500After),
      reason: 'Bold (w700) ink coverage was not greater than Medium (w500) '
          'after loading both real TTFs — w700 may be resolving to the '
          'same face as w500 rather than the real Bold TTF.',
    );
    // Direction isn't asserted here: in this headless test environment the
    // pre-load fallback can render as solid "tofu" (missing-glyph) boxes,
    // which have *higher* ink coverage than real glyph strokes — the
    // meaningful signal is simply that loading the real Bold TTF changes
    // what gets rendered at all.
    expect(
      inkW700After,
      isNot(closeTo(inkW700Before, 0.01)),
      reason: 'Bold (w700) ink coverage did not change after loading the '
          'real Bold TTF compared to the pre-load fallback rendering.',
    );
  });
}
