// STITCH-HANDOVER.md §11/§12 (Customize Category Sheet): the "Background Color"
// swatches, originally 20 from `customize-category.html`'s own color-
// picker section (`data-bg-class`/`data-color-name` per `<button>`). This
// screen was generated with its own raw Tailwind palette (`sprout-*`,
// `gray-*`, `emerald-*`, ...), not the Material-3-ish token system shared by
// `shopping-list.html`/`share-list.html`/etc. — see STITCH-HANDOVER.md §1's
// caveat that not every Stitch screen shares one system. These values are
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
//
// Issue #45: capped at 6 (the first five of Stitch's list plus Sky Blue, so
// blue and orange both survive). Categories saved with a removed id fall back
// to [fmDefaultCategorySwatch] via [fmCategorySwatchOrDefault].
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

/// Provenance: `customize-category-wrapped.txt` lines 258-378 (the original 20,
/// in markup order); trimmed to 6 per issue #45.
final List<FmCategorySwatch> fmCategorySwatches = <FmCategorySwatch>[
  FmCategorySwatch(id: _slug('Botanical Green'), label: 'Botanical Green', background: const Color(0xFFD1FAE5), checkColor: const Color(0xFF064E3B)),
  FmCategorySwatch(id: _slug('Sage Green'), label: 'Sage Green', background: const Color(0xFFD5E5D5), checkColor: const Color(0xFF1F2937)),
  FmCategorySwatch(id: _slug('Fresh Mint'), label: 'Fresh Mint', background: const Color(0xFFCCFBF1), checkColor: const Color(0xFF134E4A)),
  FmCategorySwatch(id: _slug('Warm Terracotta'), label: 'Warm Terracotta', background: const Color(0xFFFED7AA), checkColor: const Color(0xFF7C2D12)),
  FmCategorySwatch(id: _slug('Amber Gold'), label: 'Amber Gold', background: const Color(0xFFFEF3C7), checkColor: const Color(0xFF78350F)),
  FmCategorySwatch(id: _slug('Sky Blue'), label: 'Sky Blue', background: const Color(0xFFE0F2FE), checkColor: const Color(0xFF0C4A6E)),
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

/// The swatch to *display* for a persisted [id]: the matching swatch, or
/// [fmDefaultCategorySwatch] when [id] is no longer offered (a colour removed
/// from the picker, e.g. by issue #45's cap at 6). Use this wherever a saved
/// colour is rendered or pre-selected so removed ids fall back consistently.
FmCategorySwatch fmCategorySwatchOrDefault(String? id) => fmCategorySwatchById(id) ?? fmDefaultCategorySwatch;
