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

/// Ground truth: `edit-list-sheet-wrapped.txt` lines 250-262, in order;
/// Sky Blue retuned to #182254 and Citrus Amber to #E37505, Yellow inserted,
/// White/Black appended — all 2026-10-02, to cover common supermarket brand
/// colours for the letter-badge feature (`list_badge.dart`).
final List<FmListSwatch> fmListSwatches = <FmListSwatch>[
  FmListSwatch(id: _slug('Forest Green'), label: 'Forest Green', color: const Color(0xFF3A7D44)),
  FmListSwatch(id: _slug('Coral'), label: 'Coral', color: const Color(0xFFE06D53)),
  FmListSwatch(id: _slug('Citrus Amber'), label: 'Citrus Amber', color: const Color(0xFFE37505)),
  // Added 2026-10-02 so a Lidl-style list can match its signature yellow.
  FmListSwatch(id: _slug('Yellow'), label: 'Yellow', color: const Color(0xFFFFF000)),
  FmListSwatch(id: _slug('Sky Blue'), label: 'Sky Blue', color: const Color(0xFF182254)),
  FmListSwatch(id: _slug('Lavender Berry'), label: 'Lavender Berry', color: const Color(0xFF826BB0)),
  FmListSwatch(id: _slug('Dusty Teal'), label: 'Dusty Teal', color: const Color(0xFF3D8C83)),
  // White and Black added 2026-10-02 for supermarket-style letter badges.
  FmListSwatch(id: _slug('White'), label: 'White', color: const Color(0xFFFFFFFF)),
  FmListSwatch(id: _slug('Black'), label: 'Black', color: const Color(0xFF000000)),
];

FmListSwatch get fmDefaultListSwatch => fmListSwatches.first;

FmListSwatch? fmListSwatchById(String? id) {
  if (id == null) return null;
  for (final FmListSwatch swatch in fmListSwatches) {
    if (swatch.id == id) return swatch;
  }
  return null;
}

