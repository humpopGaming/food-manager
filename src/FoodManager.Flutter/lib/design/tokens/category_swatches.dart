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
//
// P2 (premium): [fmCategorySwatches] stays the free set. [fmPremiumCategorySwatches]
// are extra colours that only Premium can pick; [fmCategorySwatchById] resolves
// both, so a category saved with a premium colour keeps showing it after the
// subscription lapses (data is never stripped, the user just can't pick more).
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

/// Extra colours unlocked by `Feature.moreIcons`. Ids must never collide with
/// [fmCategorySwatches]; they are shown after the free ones, locked for free users.
final List<FmCategorySwatch> fmPremiumCategorySwatches = <FmCategorySwatch>[
  FmCategorySwatch(id: _slug('Coral Blossom'), label: 'Coral Blossom', background: const Color(0xFFFFCCD5), checkColor: const Color(0xFF881337)),
  FmCategorySwatch(id: _slug('Warm Olive'), label: 'Warm Olive', background: const Color(0xFFE2E8B8), checkColor: const Color(0xFF3F4A0B)),
  FmCategorySwatch(id: _slug('Chocolate Clay'), label: 'Chocolate Clay', background: const Color(0xFFE4CBAF), checkColor: const Color(0xFF451A03)),
  FmCategorySwatch(id: _slug('Lavender Mist'), label: 'Lavender Mist', background: const Color(0xFFEDE9FE), checkColor: const Color(0xFF4C1D95)),
  FmCategorySwatch(id: _slug('Rose Petal'), label: 'Rose Petal', background: const Color(0xFFFCE7F3), checkColor: const Color(0xFF831843)),
  FmCategorySwatch(id: _slug('Lemon Zest'), label: 'Lemon Zest', background: const Color(0xFFFEF9C3), checkColor: const Color(0xFF713F12)),
  FmCategorySwatch(id: _slug('Ocean Foam'), label: 'Ocean Foam', background: const Color(0xFFCFFAFE), checkColor: const Color(0xFF164E63)),
  FmCategorySwatch(id: _slug('Periwinkle'), label: 'Periwinkle', background: const Color(0xFFE0E7FF), checkColor: const Color(0xFF312E81)),
  FmCategorySwatch(id: _slug('Soft Slate'), label: 'Soft Slate', background: const Color(0xFFE2E8F0), checkColor: const Color(0xFF1E293B)),
  FmCategorySwatch(id: _slug('Peach Cream'), label: 'Peach Cream', background: const Color(0xFFFFEDD5), checkColor: const Color(0xFF9A3412)),
  FmCategorySwatch(id: _slug('Spring Lime'), label: 'Spring Lime', background: const Color(0xFFECFCCB), checkColor: const Color(0xFF365314)),
  FmCategorySwatch(id: _slug('Blush Berry'), label: 'Blush Berry', background: const Color(0xFFFAE8FF), checkColor: const Color(0xFF701A75)),
];

/// Free swatches followed by the Premium ones, in picker order.
final List<FmCategorySwatch> fmAllCategorySwatches = <FmCategorySwatch>[...fmCategorySwatches, ...fmPremiumCategorySwatches];

/// The default swatch a brand-new customize session falls back to when a
/// category has no persisted `color` yet — Stitch's own mock always shows
/// the first swatch ("Botanical Green") pre-selected.
FmCategorySwatch get fmDefaultCategorySwatch => fmCategorySwatches.first;

FmCategorySwatch? fmCategorySwatchById(String? id) {
  if (id == null) return null;
  for (final FmCategorySwatch swatch in fmAllCategorySwatches) {
    if (swatch.id == id) return swatch;
  }
  return null;
}

/// The swatch to *display* for a persisted [id]: the matching swatch, or
/// [fmDefaultCategorySwatch] when [id] is no longer offered (a colour removed
/// from the picker, e.g. by issue #45's cap at 6). Use this wherever a saved
/// colour is rendered or pre-selected so removed ids fall back consistently.
FmCategorySwatch fmCategorySwatchOrDefault(String? id) => fmCategorySwatchById(id) ?? fmDefaultCategorySwatch;
