import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../design/list/list_row.dart' show FmRowDragGrip, FmRowLockedBadge;
import '../models/category.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import '../services/app_services.dart';
import '../services/list_repository.dart';

/// Manage categories for one [ShoppingList] — inline add (with icon preview
/// + quick-suggestion chips), full customize (name/icon/color + delete) via
/// the shared [FmCustomizeCategorySheet] bottom sheet (double-tap — replaces
/// the earlier rename-only [FmEditCategorySheet] flow, STITCH-HANDOVER.md
/// §11/§12), delete (guarded for the locked "Uncategorized" row, swipe, or
/// the sheet's own Delete Category action), reorder (long-press drag,
/// FR-012), and a "reset to default" action that restores this list's
/// category order to the app's natural (unfiltered) category order.
///
/// App redesign (Stitch, spec 014, STITCH-HANDOVER.md §9/§10): rebuilt from
/// scratch against `manage-categories.html` — this screen was previously
/// dark/pre-Stitch (see `list_row.dart`'s now-stale `cardStyle` doc comment).
/// Renders light regardless of the app's ambient (dark) theme via a local
/// `Theme` wrapper, same gap-avoidance pattern `ShoppingListPage`/
/// `showFmShareListSheet`/`showFmDestructiveConfirmDialog`/
/// `showFmListOptionsSheet` already established — this page is reached via
/// `Navigator.push` from `ShoppingListPage`, which mounts it above that
/// page's own local `Theme` wrapper (on the shared root `Navigator`), not
/// inside it.
///
/// Deviations from the real markup, each flagged rather than silently
/// changed:
/// - Stitch's page mockup includes the app's persistent top header (logo/
///   search/profile) and bottom nav bar; both are stripped here since this
///   page is reached as a pushed detail screen, not standalone tab content
///   (same convention Share List Sheet/Edit Item Drawer already used for
///   their own out-of-scope persistent chrome). The "Contextual Sub-Nav Bar"
///   (back + list-name eyebrow + title + "Done" pill) becomes this page's
///   own top bar.
/// - The reorderable category list is the one region that scrolls on its
///   own (`FmReorderableRowList` owns its own `ScrollController` and
///   geometric hit-testing against its own viewport — see
///   `reorderable_row_list.dart`'s header) rather than the whole page
///   scrolling as one region the way Stitch's flat HTML does; the info
///   banner/add-category card/aisle-sequence header above and the tip/reset
///   footer below stay fixed. Not a pixel port of the scroll model, but the
///   only realistic option without rewriting the shared drag engine's
///   viewport assumptions.
/// - Per-row icon-badge background color cycles through a small fixed
///   palette by row position (`_badgeColorFor`) **only for a category with
///   no persisted `color`** — matching Stitch's own static mock (rows 1-5's
///   distinct `bg-primary-fixed`/`bg-surface-container-high`/
///   `bg-secondary-fixed`/`bg-surface-container`/`bg-tertiary-fixed`
///   badges), which is all Stitch's mock ever needed since it has no real
///   customize flow of its own. Now that the Customize Category Sheet
///   (STITCH-HANDOVER.md §11/§12) can persist a real `Category.icon`/
///   `Category.color`, `_badgeColorForCategory` prefers that over the
///   decorative cycle, and the icon glyph prefers `category.icon` over the
///   name-keyword-derived `categoryIconFor` fallback.
/// - The Add Category card's icon preview is *not* independently tappable
///   to cycle through an arbitrary emoji set the way Stitch's JS-driven
///   mock does (`emojiSelectorBtn`) — since there is nowhere to persist a
///   manually chosen icon (same reasoning as above), the preview instead
///   live-updates from [categoryIconFor] as the name field changes, and
///   each quick-suggestion chip fills both the name and (indirectly, via
///   that same derivation) the preview. An honest reflection of what the
///   app can actually remember, not a fabricated manual-picker.
/// - "Reset to Default Market Layout" has no real "default" order to trace
///   in this app's data model (categories only ever have a *global*
///   creation order and each list's own possibly-customized
///   `categoryOrder` — there is no separate "factory" layout persisted
///   anywhere). Implemented as restoring this list's order to the global
///   category list's own natural (unfiltered) order — a real, honest
///   "undo my per-list customization" action — rather than either omitting
///   the button or faking a no-op.
/// - "Mark as staple"-style extra semantics don't apply here; nothing was
///   dropped for that reason on this screen.
class CategoryManagementPage extends StatefulWidget {
  const CategoryManagementPage({required this.services, required this.list, super.key});

  final AppServices services;
  final ShoppingList list;

  @override
  State<CategoryManagementPage> createState() => _CategoryManagementPageState();
}

/// (emoji, chip label, full category name filled on tap) — STITCH-HANDOVER.md
/// §9/§10's "Quick suggestions" row. The last entry's chip label ("Care")
/// deliberately differs from the full name it fills ("Personal Care"),
/// matching the real markup's own `data-name="Personal Care"` vs its visible
/// "🧴 Care" button text.
const List<(String emoji, String chipLabel, String fullName)> _quickSuggestions = [
  ('🥖', 'Bakery', 'Bakery'),
  ('🧃', 'Beverages', 'Beverages'),
  ('❄️', 'Frozen Foods', 'Frozen Foods'),
  ('🥨', 'Snacks', 'Snacks'),
  ('🧴', 'Care', 'Personal Care'),
];

class _CategoryManagementPageState extends State<CategoryManagementPage> {
  final TextEditingController _addController = TextEditingController();

  List<Category> _categories = <Category>[];
  Map<String, int> _itemCounts = <String, int>{};
  bool _isLoading = true;

  final Map<String, Timer> _pendingSingleTaps = <String, Timer>{};
  static const Duration _doubleTapWindow = Duration(milliseconds: 260);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final Timer timer in _pendingSingleTaps.values) {
      timer.cancel();
    }
    _addController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final List<Category> allCategories = await widget.services.categoryRepository.getAll();
    final List<ShoppingItem> items = await widget.services.shoppingListRepositoryFor(widget.list).getAll();
    if (!mounted) {
      return;
    }
    final Map<String, int> counts = <String, int>{};
    for (final ShoppingItem item in items) {
      counts[item.categoryId] = (counts[item.categoryId] ?? 0) + 1;
    }
    setState(() {
      _categories = orderCategoriesForList(allCategories, widget.list.categoryOrder);
      _itemCounts = counts;
      _isLoading = false;
    });
  }

  bool _isLocked(Category category) => category.id == kUncategorizedId;

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _commitAdd() async {
    final String raw = _addController.text.trim();
    _addController.clear();
    setState(() {});
    if (raw.isEmpty) {
      return;
    }
    final String name = raw[0].toUpperCase() + raw.substring(1);
    final int lockedIndex = _categories.indexWhere(_isLocked);
    final Category added = await widget.services.categoryRepository.add(
      Category(id: '', name: name, isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      if (lockedIndex == -1) {
        _categories.add(added);
      } else {
        _categories.insert(lockedIndex, added);
      }
    });
    _showSnack('$name added');
  }

  void _fillQuickSuggestion(String fullName) {
    setState(() {
      _addController.text = fullName;
      _addController.selection = TextSelection.collapsed(offset: fullName.length);
    });
  }

  Future<void> _customize(Category category) async {
    await showFmCustomizeCategorySheet(
      context,
      currentName: category.name,
      currentIcon: category.icon,
      currentColor: category.color,
      onSave: (FmCustomizeCategoryResult result) {
        setState(() {
          category.name = result.name;
          category.icon = result.icon;
          category.color = result.color;
        });
        unawaited(widget.services.categoryRepository.update(
          category.id,
          name: result.name,
          icon: result.icon,
          color: result.color,
        ));
      },
      onDelete: () => unawaited(_delete(category)),
    );
  }

  void _handleNameDoubleTap(Category category) {
    _pendingSingleTaps[category.id]?.cancel();
    _pendingSingleTaps.remove(category.id);
    unawaited(_customize(category));
  }

  void _handleNameSingleTap(Category category) {
    _pendingSingleTaps[category.id]?.cancel();
    _pendingSingleTaps[category.id] = Timer(_doubleTapWindow, () {
      _pendingSingleTaps.remove(category.id);
    });
  }

  Future<void> _delete(Category category) async {
    if (_isLocked(category)) {
      return;
    }
    setState(() => _categories.removeWhere((Category c) => c.id == category.id));
    await widget.services.categoryRepository.delete(category.id);
    if (!mounted) {
      return;
    }
    _showSnack('${category.name} moved to Uncategorized');
  }

  void _handleReorder(int oldIndex, int newIndex) {
    final Category dragged = _categories[oldIndex];
    if (_isLocked(dragged)) {
      return;
    }
    setState(() {
      _categories.removeAt(oldIndex);
      final int lockedIndex = _categories.indexWhere(_isLocked);
      final int clamped = lockedIndex == -1 ? newIndex : newIndex.clamp(0, lockedIndex);
      _categories.insert(clamped, dragged);
    });
    unawaited(widget.services.listRepository
        .setCategoryOrder(widget.list.id, _categories.map((Category c) => c.id).toList()));
  }

  Future<void> _resetLayout() async {
    final List<Category> natural = await widget.services.categoryRepository.getAll();
    if (!mounted) {
      return;
    }
    // Defensive: the locked category always sorts last regardless of where
    // the global category list happens to put it.
    final List<Category> ordered = List<Category>.of(natural)
      ..sort((Category a, Category b) {
        final bool aLocked = _isLocked(a);
        final bool bLocked = _isLocked(b);
        if (aLocked == bLocked) {
          return 0;
        }
        return aLocked ? 1 : -1;
      });
    setState(() => _categories = ordered);
    await widget.services.listRepository.setCategoryOrder(widget.list.id, ordered.map((Category c) => c.id).toList());
    if (!mounted) {
      return;
    }
    _showSnack('Layout restored to default');
  }

  /// The persisted swatch (Customize Category Sheet, STITCH-HANDOVER.md
  /// §11/§12) when [category] has one, else the pre-existing decorative
  /// cycling fallback (see this file's header).
  Color _badgeColorForCategory(Category category, int index, FmColorScheme colors) {
    final FmCategorySwatch? swatch = fmCategorySwatchById(category.color);
    if (swatch != null) {
      return swatch.background;
    }
    return _badgeColorFor(index, colors);
  }

  Color _badgeColorFor(int index, FmColorScheme colors) {
    switch (index % 5) {
      case 0:
        return colors.primaryFixed;
      case 1:
        return colors.surfaceContainerHigh;
      case 2:
        return colors.secondaryFixed;
      case 3:
        return colors.surfaceContainer;
      default:
        return colors.tertiaryFixed;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) {
          final FmColorScheme colors = context.fmColors;
          return Scaffold(
            backgroundColor: colors.canvas,
            body: SafeArea(
              child: Column(
                children: <Widget>[
                  _subNav(colors),
                  _infoBanner(colors),
                  _addCategoryCard(colors),
                  _aisleSequenceHeader(colors),
                  Expanded(child: _categoryList(colors)),
                  _tipFooter(colors),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _subNav(FmColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).maybePop(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.arrow_back, size: 22, color: colors.tertiary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          widget.list.name.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily,
                            fontWeight: FontWeight.w500,
                            fontSize: 11,
                            letterSpacing: 0.3,
                            color: colors.tertiary,
                          ),
                        ),
                        Text(
                          'Manage Categories',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FmTypography.categoryHeader.copyWith(color: colors.onSurface),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          GestureDetector(
            onTap: () => Navigator.of(context).maybePop(),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(FmRadius.pill),
              ),
              child: Text(
                'Done',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: colors.onPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoBanner(FmColorScheme colors) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(FmRadius.card),
        boxShadow: FmShadow.card,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: colors.primaryFixed, shape: BoxShape.circle),
            child: Icon(Icons.route, size: 18, color: colors.onPrimaryFixed),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Organize In-Store Flow',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Drag handles to align categories with your local market '
                  'aisles, or insert custom sections tailored to this list.',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 13,
                    height: 18 / 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _addCategoryCard(FmColorScheme colors) {
    final bool canAdd = _addController.text.trim().isNotEmpty;
    final String preview = categoryIconFor(_addController.text);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(FmRadius.card),
        boxShadow: FmShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'CREATE CUSTOM CATEGORY',
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontWeight: FontWeight.w500,
              fontSize: 11,
              letterSpacing: 0.3,
              color: colors.tertiary,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(FmRadius.card),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: FmShadow.card,
                  ),
                  child: Text(preview, style: const TextStyle(fontSize: 20)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('fm-category-name-input'),
                    controller: _addController,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _commitAdd(),
                    textInputAction: TextInputAction.done,
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 15,
                      color: colors.onSurface,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'Category name (e.g., Bakery, Deli)...',
                      hintStyle: TextStyle(color: colors.outline),
                    ),
                  ),
                ),
                GestureDetector(
                  key: const Key('fm-add-category-button'),
                  onTap: canAdd ? _commitAdd : null,
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: canAdd ? colors.primary : colors.outlineVariant,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.add, size: 18, color: colors.onPrimary),
                        const SizedBox(width: 4),
                        Text(
                          'Add',
                          style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                            color: colors.onPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Quick suggestions:',
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 11,
              color: colors.tertiary,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 28,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _quickSuggestions.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (BuildContext context, int index) {
                final (String emoji, String label, String fullName) = _quickSuggestions[index];
                return GestureDetector(
                  onTap: () => _fillQuickSuggestion(fullName),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(FmRadius.pill),
                    ),
                    child: Text(
                      '$emoji $label',
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontWeight: FontWeight.w500,
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _aisleSequenceHeader(FmColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                'AISLE SEQUENCE',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontWeight: FontWeight.w500,
                  fontSize: 11,
                  letterSpacing: 0.3,
                  color: colors.tertiary,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: colors.surfaceContainerHighest, shape: BoxShape.circle),
                child: Text(
                  '${_categories.length}',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: <Widget>[
              Icon(Icons.open_with, size: 14, color: colors.tertiary),
              const SizedBox(width: 4),
              Text(
                'Hold & drag',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontWeight: FontWeight.w500,
                  fontSize: 11,
                  color: colors.tertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _categoryList(FmColorScheme colors) {
    if (_isLoading) {
      return Center(child: CircularProgressIndicator(color: colors.primary));
    }
    if (_categories.isEmpty) {
      return Center(child: Text('No categories found.', style: TextStyle(color: colors.textMuted)));
    }
    return FmReorderableRowList(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      itemCount: _categories.length,
      canDrag: (int i) => !_isLocked(_categories[i]),
      onDragStarted: (_) => HapticFeedback.lightImpact(),
      // Lighter bookend to the pickup tick above (MOTION-HAPTICS-SOUND-
      // AUDIT.md §1).
      onDragEnded: (_) => HapticFeedback.selectionClick(),
      onReorder: _handleReorder,
      itemBuilder: (BuildContext context, int index, FmRowDrag drag) =>
          _categoryRow(_categories[index], index, drag, colors),
    );
  }

  Widget _categoryRow(Category category, int index, FmRowDrag drag, FmColorScheme colors) {
    final bool locked = _isLocked(category);
    final int count = _itemCounts[category.id] ?? 0;
    final Widget card = _CategoryCard(
      key: ValueKey<String>('row-${category.id}'),
      category: category,
      itemCount: count,
      locked: locked,
      badgeColor: _badgeColorForCategory(category, index, colors),
      drag: drag,
      onSingleTap: locked ? null : () => _handleNameSingleTap(category),
      onDoubleTap: locked ? null : () => _handleNameDoubleTap(category),
    );
    if (locked) {
      return card;
    }
    return Dismissible(
      key: ValueKey<String>('dismiss-${category.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(FmRadius.card),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Icon(Icons.delete_outline, color: colors.red),
      ),
      confirmDismiss: (_) async {
        // Same "point of no return" tap as the shopping list's delete
        // swipe (MOTION-HAPTICS-SOUND-AUDIT.md §1) — fires once, on
        // release past the threshold.
        HapticFeedback.mediumImpact();
        return true;
      },
      onDismissed: (_) => _delete(category),
      child: card,
    );
  }

  Widget _tipFooter(FmColorScheme colors) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(FmRadius.card),
        boxShadow: FmShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.secondaryFixed,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.tips_and_updates, size: 16, color: colors.onSecondaryFixed),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'How aisle sequencing works',
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'The category order configured above dictates your '
                      'walking route in the supermarket. Checked categories '
                      'automatically bundle your grocery rows under clear '
                      'navigational sections on the main list.',
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 13,
                        height: 18 / 13,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              GestureDetector(
                key: const Key('fm-reset-layout-button'),
                onTap: _resetLayout,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.restart_alt, size: 18, color: colors.secondary),
                    const SizedBox(width: 6),
                    Text(
                      'Reset to Default Market Layout',
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                        color: colors.secondary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'Auto-saved',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 11,
                  color: colors.tertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One reorderable category card — icon badge, name, item-count line (dotted
/// "N items in list" when non-zero, muted "0 items in list" when empty), and
/// a trailing drag grip (or [FmRowLockedBadge] for the locked row). See
/// [CategoryManagementPage]'s header for the deviations from the real
/// `manage-categories.html` markup this implements.
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.itemCount,
    required this.locked,
    required this.badgeColor,
    required this.drag,
    this.onSingleTap,
    this.onDoubleTap,
    super.key,
  });

  final Category category;
  final int itemCount;
  final bool locked;
  final Color badgeColor;
  final FmRowDrag drag;
  final VoidCallback? onSingleTap;
  final VoidCallback? onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final bool muted = itemCount == 0;
    final bool draggable = !locked && (drag.onDragStart != null || drag.onDragUpdate != null || drag.onDragEnd != null);
    final double translateY = drag.lifted ? drag.liftDy : (drag.reorderActive ? drag.displacement : 0);
    final double scale = drag.lifted ? FmDrag.liftScale : 1.0;
    final Duration duration = drag.lifted ? Duration.zero : (drag.reorderActive ? FmMotion.displace : Duration.zero);

    final Widget content = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(FmRadius.card),
        boxShadow: drag.lifted ? FmShadow.rowLifted : FmShadow.card,
      ),
      child: Opacity(
        opacity: muted ? 0.9 : 1.0,
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: badgeColor, borderRadius: BorderRadius.circular(12)),
              child: Text(category.icon ?? categoryIconFor(category.name), style: const TextStyle(fontSize: 20)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (muted)
                    Text(
                      '0 items in list',
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 13,
                        color: colors.tertiary,
                      ),
                    )
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '$itemCount item${itemCount == 1 ? '' : 's'} in list',
                          style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily,
                            fontSize: 13,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            locked ? const FmRowLockedBadge() : FmRowDragGrip(size: 20, active: drag.lifted),
          ],
        ),
      ),
    );

    final Widget gestureWrapped = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onSingleTap,
      onDoubleTap: onDoubleTap,
      onLongPressStart: draggable ? drag.onDragStart : null,
      onLongPressMoveUpdate: draggable ? drag.onDragUpdate : null,
      onLongPressEnd: draggable ? drag.onDragEnd : null,
      onLongPressCancel: draggable ? drag.onDragCancel : null,
      child: content,
    );

    return AnimatedContainer(
      duration: duration,
      curve: FmMotion.displaceCurve,
      margin: const EdgeInsets.only(bottom: 8),
      transformAlignment: Alignment.center,
      transform: Matrix4.identity()
        ..translateByDouble(0.0, translateY, 0.0, 1.0)
        ..scaleByDouble(scale, scale, scale, 1),
      child: gestureWrapped,
    );
  }
}
