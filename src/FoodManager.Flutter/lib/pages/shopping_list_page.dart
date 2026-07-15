import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/category.dart';
import '../models/category_correction.dart';
import '../models/shopping_item.dart';
import '../services/app_services.dart';
import '../services/duplicate_item_exception.dart';
import '../services/settings_service.dart';
import '../theme.dart';
import '../widgets/edit_item_sheet.dart';

/// A single row in the flattened, reorderable shopping-list view.
sealed class _Row {
  const _Row();
}

class _HeaderRow extends _Row {
  const _HeaderRow(this.category);
  final Category category;
}

class _ItemRow extends _Row {
  const _ItemRow(this.item);
  final ShoppingItem item;
}

class _CheckedHeaderRow extends _Row {
  const _CheckedHeaderRow();
}

class _CheckedNoticeRow extends _Row {
  const _CheckedNoticeRow();
}

class _CheckedItemRow extends _Row {
  const _CheckedItemRow(this.item);
  final ShoppingItem item;
}

class _EmptyNoticeRow extends _Row {
  const _EmptyNoticeRow();
}

class _FooterSpacerRow extends _Row {
  const _FooterSpacerRow();
}

/// Grouped-by-category shopping list — the main tab. Port of
/// `Views/ShoppingListPage.xaml` + `ShoppingListViewModel`.
class ShoppingListPage extends StatefulWidget {
  const ShoppingListPage({required this.services, super.key});

  final AppServices services;

  @override
  State<ShoppingListPage> createState() => _ShoppingListPageState();
}

class _ShoppingListPageState extends State<ShoppingListPage> with SingleTickerProviderStateMixin {
  final TextEditingController _addController = TextEditingController();

  List<ShoppingItem> _allItems = <ShoppingItem>[];
  List<Category> _categories = <Category>[];
  bool _isLoading = true;
  bool _checkedSectionExpanded = false;

  Timer? _autoDeleteTimer;
  AutoDeleteMinutes _autoDeleteMinutes = AutoDeleteMinutes.ten;

  Timer? _toastTimer;
  String? _toastMessage;

  Timer? _undoTimer;
  ShoppingItem? _pendingUndoItem;
  late final AnimationController _undoCountdownController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  final Map<String, Timer> _pendingSingleTaps = <String, Timer>{};
  static const Duration _doubleTapWindow = Duration(milliseconds: 260);

  String? _draggingItemId;

  bool get _isListEmpty => _allItems.isEmpty;
  List<ShoppingItem> get _checkedItems => _allItems.where((ShoppingItem i) => i.isPurchased).toList();
  int get _checkedCount => _checkedItems.length;
  bool get _allGrabbed => _allItems.isNotEmpty && _groupedItems().isEmpty && _checkedCount > 0;
  double get _progress => _allItems.isEmpty ? 0 : _checkedCount / _allItems.length;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _undoTimer?.cancel();
    _undoCountdownController.dispose();
    _autoDeleteTimer?.cancel();
    for (final Timer timer in _pendingSingleTaps.values) {
      timer.cancel();
    }
    _addController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final List<Category> categories = await widget.services.categoryRepository.getAllOrdered();
    final List<ShoppingItem> items = await widget.services.shoppingListRepository.getAll();
    final AutoDeleteMinutes autoDelete = await widget.services.settingsService.getAutoDeleteMinutes();
    if (!mounted) {
      return;
    }
    setState(() {
      _categories = categories;
      _allItems = items;
      _autoDeleteMinutes = autoDelete;
      _isLoading = false;
    });
    _startAutoDeleteSweep();
  }

  void _startAutoDeleteSweep() {
    _autoDeleteTimer ??= Timer.periodic(const Duration(seconds: 20), (_) => _sweepAutoDelete());
  }

  Future<void> _sweepAutoDelete() async {
    final DateTime cutoff = DateTime.now().toUtc().subtract(Duration(minutes: _autoDeleteMinutes.minutes));
    final List<ShoppingItem> toRemove = _allItems
        .where((ShoppingItem i) => i.isPurchased && i.checkedAt != null && i.checkedAt!.isBefore(cutoff))
        .toList();
    if (toRemove.isEmpty) {
      return;
    }
    for (final ShoppingItem item in toRemove) {
      await widget.services.shoppingListRepository.delete(item.id);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _allItems.removeWhere((ShoppingItem i) => toRemove.any((ShoppingItem r) => r.id == i.id));
    });
  }

  List<MapEntry<Category, List<ShoppingItem>>> _groupedItems() {
    final List<MapEntry<Category, List<ShoppingItem>>> result = <MapEntry<Category, List<ShoppingItem>>>[];
    for (final Category category in _categories) {
      final List<ShoppingItem> items =
          _allItems.where((ShoppingItem i) => !i.isPurchased && i.categoryId == category.id).toList();
      if (items.isNotEmpty) {
        result.add(MapEntry<Category, List<ShoppingItem>>(category, items));
      }
    }
    return result;
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toastMessage = message);
    _toastTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) {
        setState(() => _toastMessage = null);
      }
    });
  }

  Future<void> _commitAddItem() async {
    final String raw = _addController.text.trim();
    _addController.clear();
    if (raw.isEmpty) {
      return;
    }
    final String name = raw[0].toUpperCase() + raw.substring(1);
    final String categoryId = await widget.services.aiCategorizationService.suggestCategory(name, _categories);

    try {
      final ShoppingItem added = await widget.services.shoppingListRepository.add(
        ShoppingItem(
          id: '',
          name: name,
          categoryId: categoryId,
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      if (!mounted) {
        return;
      }
      setState(() => _allItems.add(added));
      final String categoryName =
          _categories.firstWhere((Category c) => c.id == categoryId, orElse: () => _categories.first).name;
      _showToast('Sorted into $categoryName');
    } on DuplicateItemException {
      _showToast('"$name" is already on your list');
    }
  }

  Future<void> _togglePurchased(ShoppingItem item) async {
    setState(() {
      item.isPurchased = !item.isPurchased;
      item.checkedAt = item.isPurchased ? DateTime.now().toUtc() : null;
    });
    await widget.services.shoppingListRepository.update(item);
  }

  Future<void> _toggleStruck(ShoppingItem item) async {
    setState(() => item.isStruck = !item.isStruck);
    await widget.services.shoppingListRepository.update(item);
  }

  void _handleNameSingleTap(ShoppingItem item) {
    _pendingSingleTaps[item.id]?.cancel();
    _pendingSingleTaps[item.id] = Timer(_doubleTapWindow, () {
      _pendingSingleTaps.remove(item.id);
      _toggleStruck(item);
    });
  }

  Future<void> _handleNameDoubleTap(ShoppingItem item) async {
    _pendingSingleTaps[item.id]?.cancel();
    _pendingSingleTaps.remove(item.id);
    final EditItemResult? result = await showEditItemSheet(context, item);
    if (result == null) {
      return;
    }
    setState(() {
      item.name = result.name;
      item.quantity = result.quantity;
      item.unit = result.unit;
      item.note = result.note;
    });
    await widget.services.shoppingListRepository.update(item);
  }

  void _clearPendingUndo() {
    _undoTimer?.cancel();
    _undoTimer = null;
    _pendingUndoItem = null;
    _undoCountdownController.stop();
    _undoCountdownController.value = 0;
  }

  Future<void> _deleteItem(ShoppingItem item) async {
    _clearPendingUndo();
    if (!_allItems.any((ShoppingItem i) => i.id == item.id)) {
      return;
    }
    setState(() {
      _allItems.removeWhere((ShoppingItem i) => i.id == item.id);
      _pendingUndoItem = item;
    });
    _undoCountdownController.value = 0;
    _undoCountdownController.forward();
    _undoTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(_clearPendingUndo);
      }
    });
    await widget.services.shoppingListRepository.delete(item.id);
  }

  Future<void> _undoDelete() async {
    final ShoppingItem? item = _pendingUndoItem;
    _clearPendingUndo();
    if (item == null) {
      return;
    }
    final ShoppingItem restored = await widget.services.shoppingListRepository.add(item);
    if (!mounted) {
      return;
    }
    setState(() => _allItems.add(restored));
  }

  /// Resolve a `ReorderableListView` drag gesture (raw old/new row indices)
  /// into a target category + anchor item, then apply it.
  void _handleReorder(List<_Row> rows, int oldIndex, int newIndex) {
    final _Row draggedRow = rows[oldIndex];
    if (draggedRow is! _ItemRow) {
      return; // Only unpurchased item rows carry a drag listener.
    }
    final ShoppingItem dragged = draggedRow.item;

    final List<_Row> remaining = List<_Row>.of(rows)..removeAt(oldIndex);
    final int clamped = newIndex.clamp(0, remaining.length);

    // The row immediately above the drop slot tells us where the item lands:
    // after that item (same category), or as the first item of that header's
    // category if the row above is a header.
    _Row? above;
    for (int i = clamped - 1; i >= 0; i--) {
      if (remaining[i] is _HeaderRow || remaining[i] is _ItemRow) {
        above = remaining[i];
        break;
      }
    }

    if (above is _ItemRow) {
      _applyReorder(dragged, categoryId: above.item.categoryId, afterItemId: above.item.id);
      return;
    }

    Category? targetCategory = above is _HeaderRow ? above.category : null;
    if (targetCategory == null) {
      // Dropped above everything reorderable: infer category from what follows.
      for (int i = clamped; i < remaining.length; i++) {
        final _Row row = remaining[i];
        if (row is _HeaderRow) {
          targetCategory = row.category;
          break;
        }
        if (row is _ItemRow) {
          targetCategory = _categories.firstWhere((Category c) => c.id == row.item.categoryId);
          break;
        }
      }
    }
    if (targetCategory == null) {
      return; // No valid category slot (e.g. dropped into the checked section).
    }
    _applyReorder(dragged, categoryId: targetCategory.id, afterItemId: null);
  }

  /// Move `dragged` into `categoryId`, positioned right after `afterItemId`
  /// (or first in that category if null). Never changes another item's category.
  Future<void> _applyReorder(ShoppingItem dragged, {required String categoryId, String? afterItemId}) async {
    final String originalCategoryId = dragged.categoryId;
    if (originalCategoryId == categoryId && dragged.id == afterItemId) {
      return;
    }
    setState(() {
      _allItems.removeWhere((ShoppingItem i) => i.id == dragged.id);
      dragged.categoryId = categoryId;
      if (afterItemId != null) {
        final int anchorIndex = _allItems.indexWhere((ShoppingItem i) => i.id == afterItemId);
        _allItems.insert(anchorIndex < 0 ? _allItems.length : anchorIndex + 1, dragged);
      } else {
        _allItems.insert(0, dragged);
      }
    });
    if (originalCategoryId != categoryId) {
      await widget.services.correctionService.record(
        CategoryCorrection(
          itemName: dragged.name,
          originalCategoryId: originalCategoryId,
          correctedCategoryId: categoryId,
          timestamp: DateTime.now().toUtc(),
        ),
      );
    }
    await widget.services.shoppingListRepository.saveAll(_allItems);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _progressBar(),
            Expanded(child: _body()),
            _toastOrUndoBar(),
            _addItemBar(),
          ],
        ),
      ),
    );
  }

  Widget _progressBar() {
    return SizedBox(
      height: 3,
      child: Stack(
        children: <Widget>[
          Container(color: AppColors.borderStrong),
          AnimatedFractionallySizedBox(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
            widthFactor: _progress.clamp(0, 1),
            child: Container(color: AppColors.primary),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }

    if (_isListEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 80),
          child: RichText(
            textAlign: TextAlign.center,
            text: TextSpan(
              style: TextStyle(fontSize: 40, fontWeight: FontWeight.bold, color: Colors.white),
              children: <InlineSpan>[
                TextSpan(text: 'Nothing to grab'),
                TextSpan(text: '.', style: TextStyle(color: AppColors.primary)),
              ],
            ),
          ),
        ),
      );
    }

    final List<_Row> rows = _buildRows();
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: rows.length,
      onReorderItem: (int oldIndex, int newIndex) => _handleReorder(rows, oldIndex, newIndex),
      onReorderStart: (int index) {
        final _Row row = rows[index];
        if (row is _ItemRow) {
          HapticFeedback.lightImpact();
          setState(() => _draggingItemId = row.item.id);
        }
      },
      onReorderEnd: (_) => setState(() => _draggingItemId = null),
      itemBuilder: (BuildContext context, int index) => _buildRowWidget(rows[index], index),
      proxyDecorator: _dragProxyDecorator,
    );
  }

  /// Lifted-row look while a drag is in flight: 1.03 scale and a heavy drop
  /// shadow so the row visibly floats above its siblings (z-order is already
  /// handled by the reorderable list rendering the dragged tile in an
  /// overlay). Row background/border tint is applied separately in
  /// [_itemRow] via [_draggingItemId] since that same widget instance is
  /// reparented into this proxy while dragging.
  Widget _dragProxyDecorator(Widget child, int index, Animation<double> animation) {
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
                  offset: Offset(0, 22 * t),
                ),
              ],
            ),
            child: Material(color: Colors.transparent, child: child),
          ),
        );
      },
    );
  }

  List<_Row> _buildRows() {
    final List<_Row> rows = <_Row>[];
    for (final MapEntry<Category, List<ShoppingItem>> group in _groupedItems()) {
      rows.add(_HeaderRow(group.key));
      for (final ShoppingItem item in group.value) {
        rows.add(_ItemRow(item));
      }
    }
    if (_checkedCount > 0) {
      rows.add(const _CheckedHeaderRow());
      if (_checkedSectionExpanded) {
        rows.add(const _CheckedNoticeRow());
        for (final ShoppingItem item in _checkedItems) {
          rows.add(_CheckedItemRow(item));
        }
      }
    }
    if (_allGrabbed) {
      rows.add(const _EmptyNoticeRow());
    }
    rows.add(const _FooterSpacerRow());
    return rows;
  }

  Widget _buildRowWidget(_Row row, int index) {
    if (row is _HeaderRow) {
      return _categoryHeader(row.category, key: ValueKey<String>('header-${row.category.id}'));
    }
    if (row is _ItemRow) {
      return _itemRow(row.item, index, key: ValueKey<String>('item-${row.item.id}'));
    }
    if (row is _CheckedHeaderRow) {
      return _checkedSectionHeader(key: const ValueKey<String>('checked-header'));
    }
    if (row is _CheckedNoticeRow) {
      return const Padding(
        key: ValueKey<String>('checked-notice'),
        padding: EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Text('All checked items are auto deleted', style: TextStyle(fontSize: 12, color: AppColors.textFaint)),
      );
    }
    if (row is _CheckedItemRow) {
      return _checkedItemRow(row.item, key: ValueKey<String>('checked-item-${row.item.id}'));
    }
    if (row is _EmptyNoticeRow) {
      return const Padding(
        key: ValueKey<String>('empty-notice'),
        padding: EdgeInsets.fromLTRB(16, 20, 16, 20),
        child: Center(
          child: Text("Everything's grabbed.", style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
        ),
      );
    }
    return const SizedBox(key: ValueKey<String>('footer-spacer'), height: 16);
  }

  Widget _categoryHeader(Category category, {required Key key}) {
    return Container(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 11),
      color: AppColors.appBackground,
      child: Text(
        category.name.toUpperCase(),
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 1.2),
      ),
    );
  }

  Widget _itemRow(ShoppingItem item, int index, {required Key key}) {
    return Dismissible(
      key: key,
      background: _swipeBackground(alignEnd: false, color: AppColors.primary, symbol: '✓'),
      secondaryBackground: _swipeBackground(alignEnd: true, color: AppColors.danger, symbol: '✕'),
      confirmDismiss: (DismissDirection direction) async {
        if (direction == DismissDirection.startToEnd) {
          await _togglePurchased(item);
          return false; // Check-off: row stays, list re-groups on rebuild.
        }
        return true; // Delete: swipe left removes the row.
      },
      onDismissed: (_) => _deleteItem(item),
      child: AnimatedContainer(
        duration: Duration.zero,
        color: _draggingItemId == item.id ? AppColors.borderStrong : AppColors.appBackground,
        foregroundDecoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: _draggingItemId == item.id ? AppColors.primary : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 3,
              height: 70,
              color: item.isPurchased ? Colors.transparent : AppColors.primary,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(13, 15, 16, 15),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    _checkbox(item),
                    const SizedBox(width: 14),
                    Expanded(child: _itemLabels(item)),
                    _dragHandle(item, index),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _swipeBackground({required bool alignEnd, required Color color, required String symbol}) {
    return Container(
      color: color,
      alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Text(symbol, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
    );
  }

  Widget _checkbox(ShoppingItem item) {
    return GestureDetector(
      onTap: () => _togglePurchased(item),
      child: Container(
        width: 24,
        height: 24,
        margin: const EdgeInsets.only(left: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: item.isPurchased ? AppColors.primary : Colors.transparent,
          border: Border.all(color: item.isPurchased ? AppColors.primary : AppColors.borderStrong, width: 2),
        ),
        child: item.isPurchased ? const Text('✓', style: TextStyle(color: AppColors.onAccentText, fontSize: 12)) : null,
      ),
    );
  }

  Widget _itemLabels(ShoppingItem item) {
    final Color textColor = (item.isPurchased || item.isStruck) ? AppColors.textMuted : AppColors.textPrimary;

    return GestureDetector(
      onTap: () => _handleNameSingleTap(item),
      onDoubleTap: () => _handleNameDoubleTap(item),
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Stack(
                alignment: Alignment.centerLeft,
                children: <Widget>[
                  Text(item.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textColor)),
                  if (item.isStruck && !item.isPurchased)
                    Positioned(
                      left: 0,
                      right: 0,
                      child: Container(height: 2, color: AppColors.primary),
                    ),
                ],
              ),
              if (item.quantity != null) ...<Widget>[
                const SizedBox(width: 8),
                Text(
                  '${item.quantity}',
                  style: const TextStyle(fontFamily: monoFont, fontSize: 11, color: AppColors.textMuted),
                ),
              ],
              if (item.unit != null) ...<Widget>[
                const SizedBox(width: 4),
                Text(item.unit!, style: const TextStyle(fontFamily: monoFont, fontSize: 11, color: AppColors.textMuted)),
              ],
            ],
          ),
          if (item.note != null) ...<Widget>[
            const SizedBox(height: 2),
            Text(item.note!, style: const TextStyle(fontSize: 13, color: AppColors.textMuted)),
          ],
        ],
      ),
    );
  }

  Widget _dragHandle(ShoppingItem item, int index) {
    if (item.isPurchased) {
      return const SizedBox(width: 56);
    }
    return ReorderableDelayedDragStartListener(
      index: index,
      child: const SizedBox(
        width: 56,
        height: 70,
        child: Center(child: Text('⠿', style: TextStyle(fontSize: 24, color: AppColors.textFaintest))),
      ),
    );
  }

  Widget _checkedSectionHeader({required Key key}) {
    return GestureDetector(
      key: key,
      onTap: () => setState(() => _checkedSectionExpanded = !_checkedSectionExpanded),
      child: Container(
        color: AppColors.surfaceSunken,
        padding: const EdgeInsets.all(16),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Center(
                child: Text(
                  '($_checkedCount) Show/Hide checked items',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textSecondary),
                ),
              ),
            ),
            Text(_checkedSectionExpanded ? '˄' : '˅', style: const TextStyle(color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _checkedItemRow(ShoppingItem item, {required Key key}) {
    return Dismissible(
      key: key,
      direction: DismissDirection.endToStart,
      background: _swipeBackground(alignEnd: true, color: AppColors.danger, symbol: '✕'),
      onDismissed: (_) => _deleteItem(item),
      child: Container(
        color: AppColors.appBackground,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: <Widget>[
            GestureDetector(
              onTap: () => _togglePurchased(item),
              child: Container(
                width: 21,
                height: 21,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.primary, border: Border.all(color: AppColors.primary, width: 2)),
                child: const Text('✓', style: TextStyle(color: AppColors.onAccentText, fontSize: 12)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                item.name,
                style: const TextStyle(fontSize: 15, color: AppColors.textMuted, decoration: TextDecoration.lineThrough),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toastOrUndoBar() {
    if (_pendingUndoItem != null) {
      return GestureDetector(
        onTap: _undoDelete,
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          color: AppColors.primary,
          child: Stack(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '"${_pendingUndoItem!.name}" removed',
                        style: const TextStyle(color: AppColors.onAccentText, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const Text(
                      'UNDO',
                      style: TextStyle(color: AppColors.onAccentText, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SizedBox(
                  height: 3,
                  child: Stack(
                    children: <Widget>[
                      Container(color: AppColors.onAccentText.withValues(alpha: 0.18)),
                      AnimatedBuilder(
                        animation: _undoCountdownController,
                        builder: (BuildContext context, Widget? _) {
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: (1 - _undoCountdownController.value).clamp(0, 1),
                              child: Container(color: AppColors.onAccentText),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_toastMessage != null) {
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(color: AppColors.surfaceCard, border: Border.all(color: AppColors.borderStrong)),
        child: Row(
          children: <Widget>[
            const Text('✦', style: TextStyle(color: AppColors.primary)),
            const SizedBox(width: 10),
            Expanded(child: Text(_toastMessage!, style: const TextStyle(color: AppColors.textPrimary))),
            const Text('AI', style: TextStyle(fontFamily: monoFont, fontWeight: FontWeight.bold, color: AppColors.primary)),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _addItemBar() {
    final bool canAdd = _addController.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      color: AppColors.appBackground,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(border: Border.all(color: AppColors.borderStrong), color: AppColors.surfaceCard),
              child: TextField(
                controller: _addController,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _commitAddItem(),
                textInputAction: TextInputAction.done,
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'Add an item…',
                  hintStyle: TextStyle(color: AppColors.textFaint),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: canAdd ? _commitAddItem : null,
            child: Container(
              width: 56,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: canAdd ? AppColors.primary : AppColors.addDisabled,
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Text('+', style: TextStyle(fontSize: 22, color: AppColors.onAccentText)),
            ),
          ),
        ],
      ),
    );
  }
}
