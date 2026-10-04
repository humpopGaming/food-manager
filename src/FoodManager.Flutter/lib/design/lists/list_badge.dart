// A list's badge on Lists Home and in the Edit List sheet: 1–2 letters from
// the list name on a coloured tile. Lists are mostly per-supermarket, and
// shipping store logos isn't workable for a worldwide app (trademarks, no
// complete set), so users get letters in colours they pick instead — e.g.
// "T" in their store's brand colours. Replaced the per-list emoji picker
// (2026-10-02); category emoji elsewhere are unaffected.
library;

import 'package:flutter/material.dart';

import '../tokens/list_swatches.dart';
import '../tokens/typography.dart';

/// Near-black used for auto letter colour on light backgrounds (DESIGN.md
/// `text-strong`).
const Color fmListBadgeDarkText = Color(0xFF22201C);

/// Hairline around very light badges (DESIGN.md `border-strong`).
const Color fmListBadgeEdge = Color(0xFFD8D0C0);

final RegExp _letterOrDigit = RegExp(r'^[\p{L}\p{N}]', unicode: true);

/// The first character of the first two words of [name] that start with a
/// letter or digit, upper-cased ("Whole Foods" → "WF", "🛒 Lidl" → "L").
/// Falls back to the name's first character when no word qualifies, and to
/// an empty string for a blank name.
String listInitials(String name) {
  final List<String> words = name.trim().split(RegExp(r'\s+')).where((String w) => w.isNotEmpty).toList();
  if (words.isEmpty) {
    return '';
  }
  final String initials = words
      .map((String w) => w.characters.first)
      .where((String c) => _letterOrDigit.hasMatch(c))
      .take(2)
      .join()
      .toUpperCase();
  return initials.isNotEmpty ? initials : words.first.characters.first;
}

/// White or [fmListBadgeDarkText], whichever contrasts more with [background].
Color fmAutoTextColorOn(Color background) {
  final double l = background.computeLuminance();
  final double vsWhite = 1.05 / (l + 0.05);
  final double vsDark = (l + 0.05) / (fmListBadgeDarkText.computeLuminance() + 0.05);
  return vsWhite >= vsDark ? Colors.white : fmListBadgeDarkText;
}

class FmListBadge extends StatelessWidget {
  const FmListBadge({
    required this.name,
    this.color,
    this.textColor,
    this.outlineColor,
    this.size = 44,
    super.key,
  });

  final String name;

  /// Background swatch id; null or unknown uses [fmDefaultListSwatch].
  final String? color;

  /// Letter swatch id; null or unknown picks white/dark for contrast.
  final String? textColor;

  /// Outline swatch id; null or unknown draws no outline.
  final String? outlineColor;

  final double size;

  @override
  Widget build(BuildContext context) {
    final Color background = (fmListSwatchById(color) ?? fmDefaultListSwatch).color;
    final Color letters = fmListAccentSwatchById(textColor)?.color ?? fmAutoTextColorOn(background);
    final Color? outline = fmListAccentSwatchById(outlineColor)?.color;
    final String initials = listInitials(name);
    final TextStyle style = TextStyle(
      fontFamily: FmTypography.bodyFontFamily,
      fontSize: size * (initials.characters.length > 1 ? 0.36 : 0.44),
      fontWeight: FontWeight.w800,
      height: 1,
    );

    // Decorative: the list name is always shown beside the badge.
    return ExcludeSemantics(
      child: Container(
        key: const Key('fm-list-badge'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(size * 0.27),
          // A hairline so a white/near-white badge doesn't vanish on a white card.
          border: background.computeLuminance() > 0.85 ? Border.all(color: fmListBadgeEdge) : null,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (outline != null)
              Text(
                initials,
                key: const Key('fm-list-badge-outline'),
                maxLines: 1,
                style: style.copyWith(
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = size * 0.07
                    ..strokeJoin = StrokeJoin.round
                    ..color = outline,
                ),
              ),
            Text(initials, maxLines: 1, style: style.copyWith(color: letters)),
          ],
        ),
      ),
    );
  }
}
