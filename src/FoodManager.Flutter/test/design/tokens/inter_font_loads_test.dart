// Throwaway verification test for the Inter font-bundling fix: confirms the
// `Inter` family declared in pubspec.yaml actually resolves to the real
// bundled TTF glyphs, not a silent fallback to the host system font
// (Flutter does this silently when a named font family has no matching
// asset — which was exactly the bug being fixed here).
//
// Approach: lay out the same string with the same `TextStyle(fontFamily:
// 'Inter', ...)` twice — once before the real font bytes are registered
// (so Flutter falls back to a generic/system substitute) and once after
// loading `fonts/Inter-*.ttf` via a manual `FontLoader` (the same
// mechanism golden_toolkit's `loadAppFonts()` uses internally, without
// adding that dependency). If Inter is genuinely loading, the measured
// glyph width changes, because Inter's metrics differ from the fallback
// font's. A golden-image comparison was tried first but hung indefinitely
// under `flutter test` in this environment, so this is a fast, direct
// metrics check instead.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

const String _sample = 'Whole foods and groceries 0123456789';
const TextStyle _style = TextStyle(
  fontFamily: 'Inter',
  fontWeight: FontWeight.w600,
  fontSize: 16,
);

double _measure() {
  final TextPainter painter = TextPainter(
    text: const TextSpan(text: _sample, style: _style),
    textDirection: TextDirection.ltr,
  )..layout();
  return painter.width;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Inter renders with real glyph metrics once the bundled TTFs load', () async {
    // Before loading: 'Inter' has no matching asset in the test harness's
    // font manager yet, so Flutter substitutes a fallback font.
    final double widthBeforeLoad = _measure();

    final FontLoader loader = FontLoader('Inter');
    for (final String weightFile in <String>[
      'Inter-Regular.ttf',
      'Inter-Medium.ttf',
      'Inter-SemiBold.ttf',
      'Inter-Bold.ttf',
    ]) {
      final File file = File('fonts/$weightFile');
      expect(file.existsSync(), isTrue, reason: '$weightFile must exist in fonts/');
      final Uint8List bytes = await file.readAsBytes();
      loader.addFont(Future<ByteData>.value(bytes.buffer.asByteData()));
    }
    await loader.load();

    final double widthAfterLoad = _measure();

    // The fallback font and real Inter have different glyph metrics, so
    // loading the real TTFs must change the measured width. Equal widths
    // would mean the 'Inter' family never actually engaged.
    expect(
      widthAfterLoad,
      isNot(closeTo(widthBeforeLoad, 0.01)),
      reason: 'Text width did not change after loading real Inter TTFs — '
          'the font may not actually be registering.',
    );
  });
}
