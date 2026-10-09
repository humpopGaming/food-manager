// STITCH-HANDOVER.md §15/§16 (Edit List Sheet): the 6 accent-color swatches
// from `edit-list-sheet.html`'s icon/color customizer. Kept as their own
// small dedicated palette (like `category_swatches.dart`) rather than
// `FmColorScheme` tokens — these are user-choosable per-list content, not
// reusable UI-role tokens, and this screen (like the Customize Category
// Sheet) uses its own raw Tailwind palette, not the shared M3 token system.
library;

import 'package:flutter/widgets.dart';

@immutable
class FmListSwatch {
  const FmListSwatch({required this.id, required this.label, required this.color});

  /// Stable, persisted identifier — a slug of [label], stored on
  /// `ShoppingList.color`.
  final String id;
  final String label;
  final Color color;
}

String _slug(String label) => label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');

/// The background picker's swatches. Ground truth: `edit-list-sheet-wrapped.txt`
/// lines 250-262, in order; capped at 6 (issue #43), keeping a blue (Sky Blue)
/// and an orange (Citrus Amber). Sky Blue was retuned to #182254, Citrus Amber
/// to #E37505 and Yellow inserted on 2026-10-02. Dusty Teal was dropped; a list
/// still saved with that id silently falls back to [fmDefaultListSwatch].
final List<FmListSwatch> fmListSwatches = <FmListSwatch>[
  FmListSwatch(id: _slug('Forest Green'), label: 'Forest Green', color: const Color(0xFF3A7D44)),
  FmListSwatch(id: _slug('Coral'), label: 'Coral', color: const Color(0xFFE06D53)),
  FmListSwatch(id: _slug('Citrus Amber'), label: 'Citrus Amber', color: const Color(0xFFE37505)),
  // Added 2026-10-02 so a Lidl-style list can match its signature yellow.
  FmListSwatch(id: _slug('Yellow'), label: 'Yellow', color: const Color(0xFFFFF000)),
  FmListSwatch(id: _slug('Sky Blue'), label: 'Sky Blue', color: const Color(0xFF182254)),
  FmListSwatch(id: _slug('Lavender Berry'), label: 'Lavender Berry', color: const Color(0xFF826BB0)),
];

final List<FmListSwatch> _extraAccentSwatches = <FmListSwatch>[
  // White and Black added 2026-10-02 for supermarket-style letter badges; kept
  // for the Letters/Outline rows only (background picker stays at 6, issue #43).
  FmListSwatch(id: _slug('White'), label: 'White', color: const Color(0xFFFFFFFF)),
  FmListSwatch(id: _slug('Black'), label: 'Black', color: const Color(0xFF000000)),
];

/// Palette for the Letters and Outline rows: the background swatches plus
/// White and Black.
final List<FmListSwatch> fmListAccentSwatches = <FmListSwatch>[...fmListSwatches, ..._extraAccentSwatches];

/// Extra list colours unlocked by `Feature.moreIcons` (P2). Shown after the free
/// swatches, locked for free users. A list saved with one keeps it after the
/// subscription lapses: the by-id lookups below resolve these too. Ids must never
/// collide with the free swatches or White/Black.
final List<FmListSwatch> fmPremiumListSwatches = <FmListSwatch>[
  FmListSwatch(id: _slug('Ocean Teal'), label: 'Ocean Teal', color: const Color(0xFF0F766E)),
  FmListSwatch(id: _slug('Crimson'), label: 'Crimson', color: const Color(0xFFB3263E)),
  FmListSwatch(id: _slug('Plum'), label: 'Plum', color: const Color(0xFF6B2D5C)),
  FmListSwatch(id: _slug('Slate'), label: 'Slate', color: const Color(0xFF475569)),
  FmListSwatch(id: _slug('Chocolate'), label: 'Chocolate', color: const Color(0xFF6F4E37)),
  FmListSwatch(id: _slug('Rose Pink'), label: 'Rose Pink', color: const Color(0xFFE75480)),
];

FmListSwatch get fmDefaultListSwatch => fmListSwatches.first;

/// Resolves a list background id against the 6 free background swatches and the
/// Premium extras ([fmPremiumListSwatches]);
/// null (including White/Black, Dusty Teal) means callers fall back to
/// [fmDefaultListSwatch].
FmListSwatch? fmListSwatchById(String? id) => _byId(fmListSwatches, id) ?? _byId(fmPremiumListSwatches, id);

/// Resolves a Letters/Outline id against [fmListAccentSwatches] (6 + White +
/// Black) and the Premium extras; null means Auto / None.
FmListSwatch? fmListAccentSwatchById(String? id) => _byId(fmListAccentSwatches, id) ?? _byId(fmPremiumListSwatches, id);

FmListSwatch? _byId(List<FmListSwatch> swatches, String? id) {
  if (id == null) return null;
  for (final FmListSwatch swatch in swatches) {
    if (swatch.id == id) return swatch;
  }
  return null;
}
