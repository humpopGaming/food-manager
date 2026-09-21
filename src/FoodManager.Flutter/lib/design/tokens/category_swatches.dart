// STITCH-HANDOVER.md §11/§12 (Customize Category Sheet): the 20 curated
// "Background Color" swatches from `customize-category.html`'s own color-
// picker section (`data-bg-class`/`data-color-name` per `<button>`). This
// screen was generated with its own raw Tailwind palette (`sprout-*`,
// `gray-*`, `emerald-*`, ...), not the Material-3-ish token system shared by
// `shopping-list.html`/`share-list.html`/etc. — see STITCH-HANDOVER.md §1's
// caveat that not every Stitch screen shares one system. These 20 values are
// therefore kept as their own dedicated palette (a content list, like
// `category_management_page.dart`'s `_quickSuggestions`), not folded into
// `FmColorScheme` — they're choices a user picks for a category, not reusable
// UI-role tokens.
//
// Values are Tailwind v3's well-known default palette (e.g. `emerald-100`)
// wherever the markup used a stock class name; five swatches (Sage Green,
// Warm Terracotta, Coral Blossom, Warm Olive, Chocolate Clay) gave a literal
// arbitrary hex directly in the markup (`bg-[#d5e5d5]` etc.) — those are
// copied verbatim. [checkColor] is the tick-mark color Stitch's own markup
// pairs with each swatch (`text-*-900 swatch-check` etc.), used only for the
// picker's own selected-state checkmark, not for any badge elsewhere.
library;

import 'package:flutter/widgets.dart';

@immutable
class FmCategorySwatch {
  const FmCategorySwatch({required this.id, required this.label, required this.background, required this.checkColor});

  /// Stable, persisted identifier — a slug of [label] (e.g.
  /// `"botanical-green"`), stored on `Category.color`.
  final String id;

  /// Display name shown nowhere in the picker itself (Stitch has no visible
  /// color-name label live) but kept for a11y/debugging and to derive [id].
  final String label;

  final Color background;
  final Color checkColor;
}

String _slug(String label) => label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');

/// Ground truth: `customize-category-wrapped.txt` lines 258-378, in the same
/// order the real markup lists them.
final List<FmCategorySwatch> fmCategorySwatches = <FmCategorySwatch>[
  FmCategorySwatch(id: _slug('Botanical Green'), label: 'Botanical Green', background: const Color(0xFFD1FAE5), checkColor: const Color(0xFF064E3B)),
  FmCategorySwatch(id: _slug('Sage Green'), label: 'Sage Green', background: const Color(0xFFD5E5D5), checkColor: const Color(0xFF1F2937)),
  FmCategorySwatch(id: _slug('Fresh Mint'), label: 'Fresh Mint', background: const Color(0xFFCCFBF1), checkColor: const Color(0xFF134E4A)),
  FmCategorySwatch(id: _slug('Warm Terracotta'), label: 'Warm Terracotta', background: const Color(0xFFFED7AA), checkColor: const Color(0xFF7C2D12)),
  FmCategorySwatch(id: _slug('Amber Gold'), label: 'Amber Gold', background: const Color(0xFFFEF3C7), checkColor: const Color(0xFF78350F)),
  FmCategorySwatch(id: _slug('Dijon Mustard'), label: 'Dijon Mustard', background: const Color(0xFFFEF08A), checkColor: const Color(0xFF713F12)),
  FmCategorySwatch(id: _slug('Crisp Peach'), label: 'Crisp Peach', background: const Color(0xFFFFEDD5), checkColor: const Color(0xFF431407)),
  FmCategorySwatch(id: _slug('Vintage Rose'), label: 'Vintage Rose', background: const Color(0xFFFFE4E6), checkColor: const Color(0xFF881337)),
  FmCategorySwatch(id: _slug('Coral Blossom'), label: 'Coral Blossom', background: const Color(0xFFFFCCD5), checkColor: const Color(0xFF4C0519)),
  FmCategorySwatch(id: _slug('French Lavender'), label: 'French Lavender', background: const Color(0xFFF3E8FF), checkColor: const Color(0xFF581C87)),
  FmCategorySwatch(id: _slug('Soft Violet'), label: 'Soft Violet', background: const Color(0xFFDDD6FE), checkColor: const Color(0xFF4C1D95)),
  FmCategorySwatch(id: _slug('Sky Blue'), label: 'Sky Blue', background: const Color(0xFFE0F2FE), checkColor: const Color(0xFF0C4A6E)),
  FmCategorySwatch(id: _slug('Ocean Mist'), label: 'Ocean Mist', background: const Color(0xFFDBEAFE), checkColor: const Color(0xFF1E3A8A)),
  FmCategorySwatch(id: _slug('Teal Waters'), label: 'Teal Waters', background: const Color(0xFF99F6E4), checkColor: const Color(0xFF042F2E)),
  FmCategorySwatch(id: _slug('Warm Olive'), label: 'Warm Olive', background: const Color(0xFFE2E8B8), checkColor: const Color(0xFF1A2E05)),
  FmCategorySwatch(id: _slug('Chocolate Clay'), label: 'Chocolate Clay', background: const Color(0xFFE4CBAF), checkColor: const Color(0xFF451A03)),
  FmCategorySwatch(id: _slug('Warm Stone'), label: 'Warm Stone', background: const Color(0xFFE7E5E4), checkColor: const Color(0xFF292524)),
  FmCategorySwatch(id: _slug('Soft Charcoal'), label: 'Soft Charcoal', background: const Color(0xFFE2E8F0), checkColor: const Color(0xFF1E293B)),
  FmCategorySwatch(id: _slug('Spiced Plum'), label: 'Spiced Plum', background: const Color(0xFFFAE8FF), checkColor: const Color(0xFF4A044E)),
  FmCategorySwatch(id: _slug('Sunny Lemon'), label: 'Sunny Lemon', background: const Color(0xFFFEF9C3), checkColor: const Color(0xFF854D0E)),
];

/// The default swatch a brand-new customize session falls back to when a
/// category has no persisted `color` yet — Stitch's own mock always shows
/// the first swatch ("Botanical Green") pre-selected.
FmCategorySwatch get fmDefaultCategorySwatch => fmCategorySwatches.first;

FmCategorySwatch? fmCategorySwatchById(String? id) {
  if (id == null) return null;
  for (final FmCategorySwatch swatch in fmCategorySwatches) {
    if (swatch.id == id) return swatch;
  }
  return null;
}
