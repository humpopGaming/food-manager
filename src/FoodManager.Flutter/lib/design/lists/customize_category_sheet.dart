// STITCH-HANDOVER.md §11/§12 (round 11/12, 2026-09-15): the "Customize
// Category Sheet - Sprout Market" screen
// (`.gstack/browse-reports/stitch-check/html/customize-category.html`,
// `data-purpose="category-customization-sheet"`) — a name field, a 20-swatch
// background-color picker, and a searchable/filterable icon grid, with
// Cancel / Save Category / Delete Category actions. Opened from
// `CategoryManagementPage` on double-tapping an unlocked category row,
// **replacing** the double-tap → `FmEditCategorySheet` (rename-only) flow —
// see `category_management_page.dart`'s own header for that swap. Stitch's
// own footer comment marks the Delete action "(Editing existing item)" and
// the screen has no "add new" affordance of its own, so this sheet is
// reached only for an already-existing category; new-category creation stays
// on Manage Categories' existing inline add-card (unchanged, no color/icon
// picker there — out of scope, flagged in that file already).
//
// Real, concrete data-model change (not a display-only restyle): this screen
// exists specifically to let a user choose and persist a per-category icon
// and background color, which `Category` had no fields for before this round
// (see `category_header.dart`'s `categoryIconFor` doc comment, written when
// this screen was still unbuilt). Added `Category.icon`/`Category.color`
// (`models/category.dart`) and `CategoryRepository.update` to actually
// remember the choice — building this screen as a picker with nowhere to
// save would leave it permanently half-finished.
//
// Two decisions flagged rather than silently invented, since Stitch's own
// static mock doesn't wire either:
// - The 20 color swatches are their own dedicated palette
//   (`tokens/category_swatches.dart`), not folded into `FmColorScheme` — see
//   that file's header for why (this screen's own non-M3 raw-Tailwind
//   palette, per STITCH-HANDOVER.md §1's caveat).
// - The icon search bar / category filter chips: Stitch's own JS only wires
//   swatch/icon *selection* (`live-preview-interactions` script), not actual
//   filtering — the search placeholder claims "100+ icons" but the real
//   markup only lists 30 (the picker now offers only the first 12 — issue
//   #44, see `fmCustomizeCategoryPickerIconCount`), grouped by HTML comments that don't line up 1:1
//   with the visible filter-chip labels either. Implemented real filtering
//   here (search substring + chip match against each icon's own assigned
//   group, `_iconCatalog`) since a non-functional search bar/chip row would
//   be worse than a straightforward, honest one — group assignments are this
//   round's own reasonable call, not traced to any Stitch source.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../overlays/destructive_confirm_dialog.dart';
import '../theme.dart';
import '../tokens/category_swatches.dart';
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

/// The committed result of "Save Category".
@immutable
class FmCustomizeCategoryResult {
  const FmCustomizeCategoryResult({required this.name, required this.icon, required this.color});

  final String name;
  final String icon;

  /// A `fmCategorySwatches` id.
  final String color;
}

class _IconOption {
  const _IconOption(this.emoji, this.group);
  final String emoji;
  final String group;
}

/// Issue #44 / P2: free users can pick only the first this-many icons of
/// [_iconCatalog]; the rest are Premium (`Feature.moreIcons`). A free user never
/// sees them; a "More icons" button after the grid opens the paywall instead. A category already saved
/// with a Premium icon keeps rendering it everywhere (icons are stored and drawn
/// as plain emoji, never looked up in the catalog) and keeps it on save unless
/// another is picked, even after the subscription lapses.
const int fmCustomizeCategoryPickerIconCount = 12;

// Ground truth: `customize-category-wrapped.txt` lines 433-556 (the 30 emoji,
// in this order). The order matters: it decides which 12 the picker shows.
//
// Only the first [fmCustomizeCategoryPickerIconCount] (12) entries are free;
// the remaining ones are unlocked by Premium (P2, re-offering what issue #44
// had hidden, plus extra emoji).
const List<_IconOption> _iconCatalog = <_IconOption>[
  _IconOption('🥫', 'Pantry & Spices'),
  _IconOption('🥬', 'Produce & Fruit'),
  _IconOption('🥕', 'Produce & Fruit'),
  _IconOption('🍎', 'Produce & Fruit'),
  _IconOption('🍌', 'Produce & Fruit'),
  _IconOption('🥑', 'Produce & Fruit'),
  _IconOption('🍞', 'Bakery & Grains'),
  _IconOption('🥐', 'Bakery & Grains'),
  _IconOption('🥖', 'Bakery & Grains'),
  _IconOption('🧀', 'Dairy'),
  _IconOption('🥛', 'Dairy'),
  _IconOption('🥩', 'Meat & Seafood'),
  _IconOption('🐟', 'Meat & Seafood'),
  _IconOption('🍗', 'Meat & Seafood'),
  _IconOption('🥚', 'Dairy'),
  _IconOption('🫒', 'Pantry & Spices'),
  _IconOption('🧂', 'Pantry & Spices'),
  _IconOption('🍯', 'Pantry & Spices'),
  _IconOption('☕', 'Beverages'),
  _IconOption('🫖', 'Beverages'),
  _IconOption('🧃', 'Beverages'),
  _IconOption('🍷', 'Beverages'),
  _IconOption('🍦', 'Frozen'),
  _IconOption('❄️', 'Frozen'),
  _IconOption('🧼', 'Household'),
  _IconOption('🧽', 'Household'),
  _IconOption('🧴', 'Household'),
  _IconOption('🐶', 'Household'),
  _IconOption('🍫', 'Snacks'),
  _IconOption('🌾', 'Bakery & Grains'),
  // P2 (premium): extra emoji, appended so the free 12 keep their position.
  _IconOption('🍇', 'Produce & Fruit'),
  _IconOption('🍓', 'Produce & Fruit'),
  _IconOption('🍊', 'Produce & Fruit'),
  _IconOption('🍋', 'Produce & Fruit'),
  _IconOption('🍅', 'Produce & Fruit'),
  _IconOption('🌽', 'Produce & Fruit'),
  _IconOption('🥔', 'Produce & Fruit'),
  _IconOption('🧅', 'Produce & Fruit'),
  _IconOption('🥓', 'Meat & Seafood'),
  _IconOption('🦐', 'Meat & Seafood'),
  _IconOption('🧈', 'Dairy'),
  _IconOption('🍝', 'Pantry & Spices'),
  _IconOption('🍚', 'Pantry & Spices'),
  _IconOption('🥜', 'Snacks'),
  _IconOption('🍪', 'Snacks'),
  _IconOption('🧻', 'Household'),
  _IconOption('🍼', 'Household'),
  _IconOption('🐱', 'Household'),
];

/// The icons a free user may pick.
final List<_IconOption> _freeIcons = _iconCatalog.take(fmCustomizeCategoryPickerIconCount).toList(growable: false);

List<String> _groupsOf(List<_IconOption> icons) =>
    icons.map((_IconOption o) => o.group).toSet().toList(growable: false);

/// The group chips a free user gets: only groups with an icon among the free
/// ones, in catalog order (no empty chips). Premium users get every group.
final List<String> fmCustomizeCategoryIconGroups = _groupsOf(_freeIcons);

/// The Customize Category sheet (opened via double-tap on an unlocked
/// `CategoryManagementPage` row): name field, background-color swatch grid,
/// searchable/filterable icon grid, and Cancel / Save Category / Delete
/// Category footer actions. See this file's header for the full anatomy/
/// decision trace against `customize-category.html`.
class FmCustomizeCategorySheet extends StatefulWidget {
  const FmCustomizeCategorySheet({
    required this.currentName,
    required this.currentIcon,
    required this.currentColor,
    required this.onSave,
    required this.onDelete,
    this.premium = false,
    this.onLockedTap,
    super.key,
  });

  /// True when the user has `Feature.moreIcons`. Free users see Premium icons
  /// and colours locked.
  final bool premium;

  /// Called when a free user taps a locked icon or colour. Opens the paywall
  /// and completes with true if they subscribed, which unlocks the sheet in
  /// place. Null = taps on locked options do nothing.
  final Future<bool> Function()? onLockedTap;

  final String currentName;

  /// Pre-selected icon — falls back to the catalog's first entry when null
  /// (no persisted icon yet). May be an icon outside the picker's 12; it is
  /// kept as the selection (and saved) unless the user picks another, and is
  /// shown as a selected "Current" preview above the grid.
  final String? currentIcon;

  /// Pre-selected swatch id — falls back to [fmDefaultCategorySwatch] when
  /// null/unrecognized (no persisted color yet).
  final String? currentColor;

  /// Invoked with the committed result when "Save Category" is tapped (only
  /// when the trimmed name is non-empty). The sheet closes itself after.
  final ValueChanged<FmCustomizeCategoryResult> onSave;

  /// Invoked when "Delete Category" is tapped, after the sheet closes
  /// itself — same ordering convention `FmEditItemSheet.onDelete` uses, so
  /// the caller's own delete flow (and its own confirmation/undo UI, if
  /// any) runs against a page that's no longer covered by this sheet.
  final VoidCallback onDelete;

  @override
  State<FmCustomizeCategorySheet> createState() => _FmCustomizeCategorySheetState();
}

class _FmCustomizeCategorySheetState extends State<FmCustomizeCategorySheet> {
  late final TextEditingController _nameController = TextEditingController(text: widget.currentName);
  late final TextEditingController _searchController = TextEditingController();
  late String _selectedIcon = widget.currentIcon ?? _iconCatalog.first.emoji;
  late String _selectedSwatchId = fmCategorySwatchOrDefault(widget.currentColor).id;
  String? _selectedGroup;
  late bool _premium = widget.premium;

  Future<void> _lockedTapped() async {
    HapticFeedback.selectionClick();
    final bool unlocked = await (widget.onLockedTap?.call() ?? Future<bool>.value(false));
    if (unlocked && mounted) setState(() => _premium = true);
  }

  /// The "More colours" / "More icons" call to action a free user sees after the
  /// free options; opens the paywall.
  Widget _morePill(FmColorScheme colors, {required Key key, required String label}) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(FmRadius.pill),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(FmRadius.pill),
        onTap: _lockedTapped,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            border: Border.all(color: colors.primary),
            borderRadius: BorderRadius.circular(FmRadius.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.more_horiz, size: 18, color: colors.primary),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _nameController.addListener(() => setState(() {}));
    _searchController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// Free swatches, plus a Premium one the category already uses (after a
  /// lapse it stays visible and selected, never stripped).
  List<FmCategorySwatch> get _availableSwatches => <FmCategorySwatch>[
        ...fmCategorySwatches,
        ...fmPremiumCategorySwatches.where((FmCategorySwatch s) => s.id == _selectedSwatchId),
      ];

  /// What this user can pick: the whole catalog for Premium, the free icons otherwise.
  List<_IconOption> get _visibleIcons => _premium ? _iconCatalog : _freeIcons;

  List<_IconOption> get _filteredIcons {
    final String query = _searchController.text.trim().toLowerCase();
    return _visibleIcons.where((_IconOption option) {
      final bool matchesGroup = _selectedGroup == null || option.group == _selectedGroup;
      final bool matchesSearch = query.isEmpty || option.group.toLowerCase().contains(query);
      return matchesGroup && matchesSearch;
    }).toList();
  }

  void _save() {
    final String trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) {
      return;
    }
    widget.onSave(FmCustomizeCategoryResult(name: trimmed, icon: _selectedIcon, color: _selectedSwatchId));
    Navigator.of(context).maybePop();
  }

  // Bug #8b (2026-09-26 QA pass): this used to delete immediately with no
  // "Are you sure?" step, unlike every other destructive action in the app
  // (list delete, item delete) — matches `showFmDestructiveConfirmDialog`'s
  // existing shopping_list_page.dart usage for deleting a list.
  Future<void> _delete() async {
    final bool? confirmed = await showFmDestructiveConfirmDialog(
      context,
      icon: Icons.delete_outline,
      title: 'Delete "${widget.currentName}"?',
      message: 'Its items will move to Uncategorized. This action cannot be undone.',
      confirmLabel: 'Yes, Delete Category',
      cancelLabel: 'Keep Category (Cancel)',
    );
    if (confirmed != true || !mounted) {
      return;
    }
    // Same medium-weight haptic as every other delete confirmation in the
    // app (MOTION-HAPTICS-SOUND-AUDIT.md §5).
    HapticFeedback.mediumImpact();
    Navigator.of(context).maybePop();
    widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
        child: Container(
          key: const Key('fm-customize-category-sheet'),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            border: Border(top: BorderSide(color: colors.surfaceContainerHigh)),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(36)),
            boxShadow: FmShadow.sheet,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _dragHandle(colors),
              _header(colors),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _nameField(colors),
                      const SizedBox(height: 20),
                      _colorSection(colors),
                      const SizedBox(height: 20),
                      _iconSection(colors),
                    ],
                  ),
                ),
              ),
              _footer(colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dragHandle(FmColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Center(
        child: Container(
          width: 40,
          height: 6,
          decoration: BoxDecoration(
            color: colors.outlineVariant.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }

  Widget _header(FmColorScheme colors) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.surfaceContainer.withValues(alpha: 0.6))),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              'Customize Category',
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(FmColorScheme colors, String text) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: FmTypography.bodyFontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: colors.onSurfaceVariant,
      ),
    );
  }

  Widget _nameField(FmColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _sectionLabel(colors, 'CATEGORY NAME'),
        const SizedBox(height: 6),
        Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const Key('fm-customize-category-name-field'),
                  controller: _nameController,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: 'Enter category name...',
                    hintStyle: TextStyle(color: colors.outline),
                  ),
                ),
              ),
              Icon(Icons.edit, size: 16, color: colors.outline),
            ],
          ),
        ),
      ],
    );
  }

  Widget _colorSection(FmColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _sectionLabel(colors, 'BACKGROUND COLOR'),
        const SizedBox(height: 8),
        // 6 fixed-size tiles wrap onto as many rows as the width needs — no
        // scrolling and no fixed height.
        Wrap(
          key: const Key('fm-customize-category-swatch-grid'),
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            for (final FmCategorySwatch swatch in _premium ? fmAllCategorySwatches : _availableSwatches)
              GestureDetector(
                key: Key('fm-customize-category-swatch-${swatch.id}'),
                onTap: () {
                  // Same light tier as any other quick, frequent option
                  // tap (MOTION-HAPTICS-SOUND-AUDIT.md §5).
                  HapticFeedback.selectionClick();
                  setState(() => _selectedSwatchId = swatch.id);
                },
                child: Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: swatch.background,
                    borderRadius: BorderRadius.circular(12),
                    border:
                        swatch.id == _selectedSwatchId ? Border.all(color: colors.primaryContainer, width: 2) : null,
                  ),
                  child: swatch.id == _selectedSwatchId ? Icon(Icons.check, size: 16, color: swatch.checkColor) : null,
                ),
              ),
            if (!_premium)
              _morePill(colors, key: const Key('fm-customize-category-more-colours'), label: 'More colours'),
          ],
        ),
      ],
    );
  }

  Widget _iconSection(FmColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _sectionLabel(colors, 'ICON'),
        const SizedBox(height: 8),
        if (!_visibleIcons.any((_IconOption o) => o.emoji == _selectedIcon)) ...<Widget>[
          _currentIconPreview(colors),
          const SizedBox(height: 8),
        ],
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.search, size: 16, color: colors.outline),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const Key('fm-customize-category-icon-search'),
                  controller: _searchController,
                  style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 13, color: colors.onSurface),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: 'Search icons (e.g. dairy, produce, bakery...)',
                    hintStyle: TextStyle(color: colors.outline, fontSize: 13),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 28,
          child: ListView.separated(
            key: const Key('fm-customize-category-chips-scroll'),
            scrollDirection: Axis.horizontal,
            itemCount: _groupsOf(_visibleIcons).length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (BuildContext context, int index) {
              final String? group = index == 0 ? null : _groupsOf(_visibleIcons)[index - 1];
              final String label = group ?? 'All';
              final bool selected = _selectedGroup == group;
              return GestureDetector(
                key: Key('fm-customize-category-chip-${group ?? 'all'}'),
                onTap: () => setState(() => _selectedGroup = group),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? colors.primaryContainer : colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(FmRadius.pill),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: selected ? colors.onPrimary : colors.onSurfaceVariant,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Container(
          key: const Key('fm-customize-category-icon-grid'),
          // Grows with the number of icons shown (issue #69): the sheet body
          // already scrolls, so the grid itself never does.
          constraints: const BoxConstraints(minHeight: 96),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow.withValues(alpha: 0.7),
            border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Builder(
            builder: (BuildContext context) {
              final List<_IconOption> icons = _filteredIcons;
              final Widget grid = icons.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          'No icons match.',
                          style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily,
                            fontSize: 13,
                            color: colors.outline,
                          ),
                        ),
                      ),
                    )
                  : GridView.builder(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 6,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 1,
                      ),
                      itemCount: icons.length,
                      itemBuilder: (BuildContext context, int index) {
                        final _IconOption option = icons[index];
                        final bool selected = option.emoji == _selectedIcon;
                        return GestureDetector(
                          key: Key('fm-customize-category-icon-${option.emoji}'),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedIcon = option.emoji);
                          },
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: selected ? colors.primaryContainer : colors.outlineVariant,
                                width: selected ? 2 : 1,
                              ),
                            ),
                            child: Text(option.emoji, style: const TextStyle(fontSize: 18)),
                          ),
                        );
                      },
                    );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  grid,
                  if (!_premium) ...<Widget>[
                    const SizedBox(height: 10),
                    _morePill(colors, key: const Key('fm-customize-category-more-icons'), label: 'More icons'),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  /// The saved icon when it isn't one of the 12 picker icons (the picker was
  /// capped; the saved icon is kept on Save). A separate row rather than a 13th
  /// grid tile so the fixed-height grid never scrolls; always shown regardless of
  /// the search/group filter, and gone once another icon is picked.
  Widget _currentIconPreview(FmColorScheme colors) {
    return Semantics(
        key: const Key('fm-customize-category-current-icon'),
        container: true,
        selected: true,
        label: 'Current icon $_selectedIcon',
        excludeSemantics: true,
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.primaryContainer, width: 2),
              ),
              child: Text(_selectedIcon, style: const TextStyle(fontSize: 18)),
            ),
            const SizedBox(width: 10),
            Text(
              'Current',
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ));
  }

  Widget _footer(FmColorScheme colors) {
    final bool canSave = _nameController.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        border: Border(top: BorderSide(color: colors.surfaceContainer)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    key: const Key('fm-customize-category-cancel'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => Navigator.of(context).maybePop(),
                    child: Container(
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border.all(color: colors.outlineVariant),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Material(
                  color: canSave ? colors.primaryContainer : colors.primaryContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    key: const Key('fm-customize-category-save'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: canSave ? _save : null,
                    child: Container(
                      height: 46,
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(Icons.check, size: 16, color: colors.onPrimary),
                          const SizedBox(width: 8),
                          Text(
                            'Save Category',
                            style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: colors.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Center(
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                key: const Key('fm-customize-category-delete'),
                borderRadius: BorderRadius.circular(8),
                onTap: _delete,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.delete_outline, size: 14, color: colors.red),
                      const SizedBox(width: 6),
                      Text(
                        'Delete Category',
                        style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.red,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Presents [FmCustomizeCategorySheet] via `showModalBottomSheet` directly
/// (a bespoke shell, not `showFmBottomSheet` — this sheet's own title-only
/// header + three-action footer doesn't fit that shell's fixed Done-only
/// slot, same reasoning `showFmShareListSheet`/`showFmEditItemSheet` already
/// give for their own sheets). Wraps in `FmAppTheme.of(...)` for the same
/// gap-avoidance reason those two document: `showModalBottomSheet`'s route
/// attaches above any page-local `Theme` wrapper.
Future<void> showFmCustomizeCategorySheet(
  BuildContext context, {
  required String currentName,
  required String? currentIcon,
  required String? currentColor,
  required ValueChanged<FmCustomizeCategoryResult> onSave,
  required VoidCallback onDelete,
  bool premium = false,
  Future<bool> Function()? onLockedTap,
}) {
  final Brightness brightness = Theme.of(context).brightness;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => Theme(
      data: FmAppTheme.of(brightness),
      child: FmCustomizeCategorySheet(
        currentName: currentName,
        currentIcon: currentIcon,
        currentColor: currentColor,
        onSave: onSave,
        onDelete: onDelete,
        premium: premium,
        onLockedTap: onLockedTap,
      ),
    ),
  );
}
