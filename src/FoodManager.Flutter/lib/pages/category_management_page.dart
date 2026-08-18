import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../models/category.dart';
import '../models/shopping_list.dart';
import '../services/app_services.dart';
import '../services/list_repository.dart';
import '../services/settings_service.dart';
import '../theme.dart';
import '../widgets/rename_category_sheet.dart';

/// Manage categories for one [ShoppingList] — inline add, rename via bottom
/// sheet, delete (guarded for the locked "Uncategorised" row), and
/// long-press drag-handle reorder of this list's own display order (FR-012).
/// Port of `Views/CategoryManagementPage.xaml` + `CategoryManagementViewModel`,
/// sharing row mechanics (swipe/drag/density) with the shopping-list page.
class CategoryManagementPage extends StatefulWidget {
  const CategoryManagementPage(
      {required this.services, required this.list, super.key});

  final AppServices services;
  final ShoppingList list;

  @override
  State<CategoryManagementPage> createState() => _CategoryManagementPageState();
}

class _CategoryManagementPageState extends State<CategoryManagementPage> {
  List<Category> _categories = <Category>[];
  bool _isLoading = true;

  Timer? _toastTimer;
  String? _toastMessage;

  String? _draggingCategoryId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final List<Category> allCategories =
        await widget.services.categoryRepository.getAll();
    await widget.services.settingsService.getListItemSize();
    if (!mounted) {
      return;
    }
    setState(() {
      _categories =
          orderCategoriesForList(allCategories, widget.list.categoryOrder);
      _isLoading = false;
    });
  }

  bool _isLocked(Category category) => category.id == kUncategorizedId;

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toastMessage = message);
    _toastTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) {
        setState(() => _toastMessage = null);
      }
    });
  }

  /// Invoked by [FmAddCategoryBar] with an already-trimmed, already
  /// title-cased name (`fmTitleCase`, matching the prototype's own
  /// `addCat()` — see the extraction spec §5 for why this replaces the
  /// page's previous first-letter-only capitalization).
  Future<void> _commitAdd(String name) async {
    final int lockedIndex = _categories.indexWhere(_isLocked);
    final Category added = await widget.services.categoryRepository.add(
      Category(
          id: '',
          name: name,
          isSystemDefault: false,
          createdAt: DateTime.now().toUtc()),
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
    _showToast('$name added');
  }

  Future<void> _rename(Category category) async {
    final String? newName =
        await showRenameCategorySheet(context, category.name);
    if (newName == null || newName == category.name) {
      return;
    }
    setState(() => category.name = newName);
    await widget.services.categoryRepository.rename(category.id, newName);
  }

  Future<void> _delete(Category category) async {
    if (_isLocked(category)) {
      return;
    }
    setState(
        () => _categories.removeWhere((Category c) => c.id == category.id));
    await widget.services.categoryRepository.delete(category.id);
    if (!mounted) {
      return;
    }
    _showToast('${category.name} moved to Uncategorised');
  }

  void _handleReorder(int oldIndex, int newIndex) {
    final Category dragged = _categories[oldIndex];
    if (_isLocked(dragged)) {
      return;
    }
    setState(() {
      _categories.removeAt(oldIndex);
      final int lockedIndex = _categories.indexWhere(_isLocked);
      final int clamped =
          lockedIndex == -1 ? newIndex : newIndex.clamp(0, lockedIndex);
      _categories.insert(clamped, dragged);
    });
    widget.services.listRepository.setCategoryOrder(
        widget.list.id, _categories.map((Category c) => c.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            // No `.prompt.md`/prototype screen backs this exact title —
            // this Flutter page is broader than the prototype's "Reorder
            // categories" subview (it also adds/renames/deletes, not just
            // reorders), so the title mirrors this app's own entry point
            // instead: the "Manage categories" overflow option that pushes
            // this page from `ShoppingListPage`. Flagged as a translation
            // decision, not a silent invention — see `top_nav_bar.dart`'s
            // header and the extraction spec's §5 for the prototype's own
            // (narrower) "Reorder categories" naming this diverges from.
            FmTopNavBar(
              title: 'Manage categories',
              showBackButton: true,
              onBack: () => Navigator.of(context).pop(),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              decoration: const BoxDecoration(
                border: Border(
                    bottom:
                        BorderSide(color: AppColors.borderSubtle, width: 1)),
              ),
              child: const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'DOUBLE-TAP TO EDIT',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                      color: AppColors.textMuted),
                ),
              ),
            ),
            Expanded(child: _body()),
            if (_toastMessage != null) _toast(_toastMessage!),
            FmAddCategoryBar(onSubmit: _commitAdd),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    return ValueListenableBuilder<ListItemSize>(
      valueListenable: widget.services.settingsService.itemSizeNotifier,
      builder: (BuildContext context, ListItemSize itemSize, _) =>
          _bodyForDensity(itemSize.fmDensity),
    );
  }

  Widget _bodyForDensity(FmDensity density) {
    if (_isLoading) {
      return const Center(
          child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_categories.isEmpty) {
      return const Center(
          child: Text('No categories found.',
              style: TextStyle(color: AppColors.textMuted)));
    }
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: _categories.length,
      onReorderItem: _handleReorder,
      onReorderStart: (int index) {
        final Category category = _categories[index];
        if (!_isLocked(category)) {
          HapticFeedback.lightImpact();
          setState(() => _draggingCategoryId = category.id);
        }
      },
      onReorderEnd: (_) => setState(() => _draggingCategoryId = null),
      itemBuilder: (BuildContext context, int index) {
        final Category category = _categories[index];
        final bool locked = _isLocked(category);
        return FmCategoryRow(
          key: ValueKey<String>(category.id),
          index: index,
          name: category.name,
          locked: locked,
          dragging: _draggingCategoryId == category.id,
          density: density,
          onDoubleTap: locked ? null : () => _rename(category),
          onSwipeDelete: locked ? null : () => _delete(category),
        );
      },
      proxyDecorator: _dragProxyDecorator,
    );
  }

  Widget _dragProxyDecorator(
      Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? _) {
        final double t = Curves.easeOut.transform(animation.value);
        return Transform.scale(
          scale: 1 + (0.03 * t),
          child: Container(
            decoration: BoxDecoration(
              boxShadow: <BoxShadow>[
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.72 * t),
                    blurRadius: 46,
                    offset: Offset(0, 22 * t)),
              ],
            ),
            child: Material(color: Colors.transparent, child: child),
          ),
        );
      },
    );
  }

  Widget _toast(String message) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
          color: AppColors.surfaceCard,
          border: Border.all(color: AppColors.borderStrong)),
      child: Row(
        children: <Widget>[
          const Text('✦', style: TextStyle(color: AppColors.primary)),
          const SizedBox(width: 10),
          Expanded(
              child: Text(message,
                  style: const TextStyle(color: AppColors.textPrimary))),
        ],
      ),
    );
  }
}

/// Maps the app's own `Settings > List item size` enum to the design
/// system's density lever — both drive the same per-density numbers
/// (`ITEM_SIZES` in the prototype), just via different app-level vs.
/// design-library types.
extension _ListItemSizeToFmDensity on ListItemSize {
  FmDensity get fmDensity => switch (this) {
        ListItemSize.small => FmDensity.small,
        ListItemSize.medium => FmDensity.medium,
        ListItemSize.large => FmDensity.large,
      };
}
