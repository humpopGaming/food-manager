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

FmListSwatch get fmDefaultListSwatch => fmListSwatches.first;

/// Resolves a list background id against the 6 background swatches only;
/// null (including White/Black, Dusty Teal) means callers fall back to
/// [fmDefaultListSwatch].
FmListSwatch? fmListSwatchById(String? id) => _byId(fmListSwatches, id);

/// Resolves a Letters/Outline id against [fmListAccentSwatches] (6 + White +
/// Black); null means Auto / None.
FmListSwatch? fmListAccentSwatchById(String? id) => _byId(fmListAccentSwatches, id);

FmListSwatch? _byId(List<FmListSwatch> swatches, String? id) {
  if (id == null) return null;
  for (final FmListSwatch swatch in swatches) {
    if (swatch.id == id) return swatch;
  }
  return null;
}
