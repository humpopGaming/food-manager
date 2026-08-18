import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../models/category.dart';
import '../models/category_correction.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import '../services/app_services.dart';
import '../services/duplicate_item_exception.dart';
import '../services/household_repository.dart';
import '../services/list_repository.dart';
import '../services/settings_service.dart';
import '../services/shopping_list_repository.dart';
import '../theme.dart';
import '../widgets/edit_item_sheet.dart';
import 'category_management_page.dart';
import 'settings_page.dart';

/// A single row in the flattened, reorderable shopping-list view.
sealed class _Row {
  const _Row();
}

class _HeaderRow extends _Row {
  const _HeaderRow(this.category, this.activeCount);
  final Category category;
  final int activeCount;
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

/// Grouped-by-category shopping list for one [ShoppingList] — reached by
/// pushing from Lists Home (FR-003). Port of `Views/ShoppingListPage.xaml` +
/// `ShoppingListViewModel`.
class ShoppingListPage extends StatefulWidget {
  const ShoppingListPage(
      {required this.services, required this.list, super.key});

  final AppServices services;
  final ShoppingList list;

  @override
  State<ShoppingListPage> createState() => _ShoppingListPageState();
}

class _ShoppingListPageState extends State<ShoppingListPage> {
  late final ShoppingListRepository _shoppingListRepository =
      widget.services.shoppingListRepositoryFor(widget.list);

  List<ShoppingItem> _allItems = <ShoppingItem>[];
  List<Category> _categories = <Category>[];
  bool _isLoading = true;
  bool _checkedSectionExpanded = false;
  bool _isOwner = true;
  bool _isSignedIn = false;
  bool _isDesignatedVoiceList = false;
  // Tracked separately from `widget.list.householdId` (a `final` field on an
  // immutable snapshot) so designating a not-yet-shared list as the Alexa
  // voice list — which seeds a new household server-side, see
  // `HouseholdRepository.designateVoiceList` — is reflected immediately here
  // without needing to re-fetch and swap out `widget.list` itself.
  String? _householdId;

  Timer? _autoDeleteTimer;
  AutoDeleteMinutes _autoDeleteMinutes = AutoDeleteMinutes.ten;

  // Replaces the old ad hoc `_toastTimer`/`_toastMessage`/`_undoTimer`/
  // `_pendingUndoItem`/`_undoCountdownController` fields — `FmToastHost`
  // owns all timer/countdown-bar state now (spec 008,
  // ToastNotifications.md). `_undoItem` is kept separately (not inside the
  // toast controller) purely so `_undoDelete()` still knows which item to
  // restore when the toast's Undo action fires.
  final FmToastController _toastController = FmToastController();
  ShoppingItem? _undoItem;

  final Map<String, Timer> _pendingSingleTaps = <String, Timer>{};
  static const Duration _doubleTapWindow = Duration(milliseconds: 260);

  bool get _isListEmpty => _allItems.isEmpty;
  List<ShoppingItem> get _checkedItems =>
      _allItems.where((ShoppingItem i) => i.isPurchased).toList();
  int get _checkedCount => _checkedItems.length;
  bool get _allGrabbed =>
      _allItems.isNotEmpty && _groupedItems().isEmpty && _checkedCount > 0;
  double get _progress =>
      _allItems.isEmpty ? 0 : _checkedCount / _allItems.length;

  @override
  void initState() {
    super.initState();
    _load();
    // A shared list's real-time hub sync is a nice-to-have on top of the
    // local-first CRUD flow above, not a hard dependency — offline/unreachable
    // shouldn't surface as an unhandled async exception.
    unawaited(widget.services
        .connectHubFor(widget.list, _shoppingListRepository)
        .catchError((_) {}));
    // Another member deleted this shared list remotely (contracts §5) — leave
    // Navigator with nothing further to show for it.
    widget.services.shoppingHubClient.onListDeleted = () {
      if (mounted) {
        Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      }
    };
    // `_load()` above only reads whatever was on disk at page-open time.
    // `HouseholdSyncService.reconcile` (triggered by the hub connect just
    // above) may still be in flight and write newer data afterward — this is
    // the only thing that tells this already-mounted page to pick that up.
    widget.services.shoppingHubClient.onReconciled = () {
      if (mounted) {
        unawaited(_load());
      }
    };
  }

  @override
  void dispose() {
    _toastController.dispose();
    _autoDeleteTimer?.cancel();
    for (final Timer timer in _pendingSingleTaps.values) {
      timer.cancel();
    }
    widget.services.shoppingHubClient.onListDeleted = null;
    widget.services.shoppingHubClient.onReconciled = null;
    unawaited(widget.services.disconnectHub());
    super.dispose();
  }

  Future<void> _load() async {
    final List<Category> allCategories =
        await widget.services.categoryRepository.getAll();
    final List<ShoppingItem> items = await _shoppingListRepository.getAll();
    final AutoDeleteMinutes autoDelete =
        await widget.services.settingsService.getAutoDeleteMinutes();
    await widget.services.settingsService.getListItemSize();
    final String deviceId =
        (await widget.services.householdRepository.read()).deviceId;
    final String? householdId = _householdId ?? widget.list.householdId;

    final bool isSignedIn =
        widget.services.googleSignInService.currentAccount != null;
    bool isDesignatedVoiceList = false;
    if (isSignedIn && householdId != null) {
      final String? idToken =
          await widget.services.googleSignInService.idToken();
      if (idToken != null) {
        final VoiceLinkStatus status = await widget.services.householdRepository
            .fetchVoiceLinkStatus(idToken);
        isDesignatedVoiceList = status.designatedHouseholdId == householdId;
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _categories =
          orderCategoriesForList(allCategories, widget.list.categoryOrder);
      _allItems = items;
      _autoDeleteMinutes = autoDelete;
      _isOwner = widget.list.isOwnedByDevice(deviceId);
      _isSignedIn = isSignedIn;
      _householdId = householdId;
      _isDesignatedVoiceList = isDesignatedVoiceList;
      _isLoading = false;
    });
    _startAutoDeleteSweep();
  }

  Future<void> _designateVoiceList() async {
    final String? idToken = await widget.services.googleSignInService.idToken();
    if (idToken == null || !mounted) {
      return;
    }
    final String householdId = await widget.services.householdRepository
        .designateVoiceList(idToken, widget.list.id);
    if (!mounted) {
      return;
    }
    setState(() {
      _householdId = householdId;
      _isDesignatedVoiceList = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text('"${widget.list.name}" is now your Alexa voice list.')),
    );
  }

  Future<void> _unlinkVoiceList() async {
    final String? idToken = await widget.services.googleSignInService.idToken();
    if (idToken == null || !mounted) {
      return;
    }
    await widget.services.householdRepository.unlinkVoiceList(idToken);
    if (!mounted) {
      return;
    }
    setState(() => _isDesignatedVoiceList = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(
              '"${widget.list.name}" is no longer your Alexa voice list.')),
    );
  }

  /// Confirms, deletes this list, then pops back to Lists Home carrying the
  /// deleted list so it can offer an undo toast there (FR-018, Acceptance
  /// Scenario 2) — mirroring existing Item-deletion undo behavior.
  Future<void> _deleteList() async {
    final bool confirmed = await showFmConfirmDialog(
      context,
      title: 'Are you sure?',
      body: 'This list and its items will be deleted.',
      confirmLabel: 'Delete',
    );
    if (!confirmed) {
      return;
    }
    await widget.services.listRepository.delete(widget.list.id);
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(widget.list);
  }

  void _startAutoDeleteSweep() {
    _autoDeleteTimer ??=
        Timer.periodic(const Duration(seconds: 20), (_) => _sweepAutoDelete());
  }

  Future<void> _sweepAutoDelete() async {
    final DateTime cutoff = DateTime.now()
        .toUtc()
        .subtract(Duration(minutes: _autoDeleteMinutes.minutes));
    final List<ShoppingItem> toRemove = _allItems
        .where((ShoppingItem i) =>
            i.isPurchased &&
            i.checkedAt != null &&
            i.checkedAt!.isBefore(cutoff))
        .toList();
    if (toRemove.isEmpty) {
      return;
    }
    for (final ShoppingItem item in toRemove) {
      await _shoppingListRepository.delete(item.id);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _allItems.removeWhere(
          (ShoppingItem i) => toRemove.any((ShoppingItem r) => r.id == i.id));
    });
  }

  List<MapEntry<Category, List<ShoppingItem>>> _groupedItems() {
    final List<MapEntry<Category, List<ShoppingItem>>> result =
        <MapEntry<Category, List<ShoppingItem>>>[];
    for (final Category category in _categories) {
      final List<ShoppingItem> items = _allItems
          .where(
              (ShoppingItem i) => !i.isPurchased && i.categoryId == category.id)
          .toList();
      if (items.isNotEmpty) {
        result.add(MapEntry<Category, List<ShoppingItem>>(category, items));
      }
    }
    return result;
  }

  /// Both call sites below (AI-sort result, duplicate-item rejection) render
  /// as `FmToastKind.added` (sparkle icon, "AI" action) — preserving the
  /// pre-migration ad hoc `_showToast`'s exact existing behavior, which
  /// never distinguished the two. See `ToastNotifications.md` §9 (decision
  /// 6) for the flagged-for-owner-review nuance.
  void _showToast(String message) {
    _toastController.show(FmToastSpec.added(message));
  }

  /// Wired to `FmAddItemBar.onSubmit`. `quantity` is the add bar's
  /// quantity-stepper value (default `1`, matching the prototype's
  /// `addItem()` — see `ShoppingListScreen.md` §4). A `quantity` of `0`
  /// (the user decremented it to nothing) is treated as "no quantity",
  /// same as the pre-migration edit-sheet-only flow's `null`.
  Future<void> _commitAddItem(String raw, int quantity) async {
    if (raw.isEmpty) {
      return;
    }
    final String name = raw[0].toUpperCase() + raw.substring(1);
    final String categoryId = await widget.services.aiCategorizationService
        .suggestCategory(name, _categories);

    try {
      final ShoppingItem added = await _shoppingListRepository.add(
        ShoppingItem(
          id: '',
          name: name,
          categoryId: categoryId,
          quantity: quantity > 0 ? quantity.toDouble() : null,
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      if (!mounted) {
        return;
      }
      setState(() => _allItems.add(added));
      final String categoryName = _categories
          .firstWhere((Category c) => c.id == categoryId,
              orElse: () => _categories.first)
          .name;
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
    await _shoppingListRepository.update(item);
  }

  Future<void> _toggleStruck(ShoppingItem item) async {
    setState(() => item.isStruck = !item.isStruck);
    await _shoppingListRepository.update(item);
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
    await _shoppingListRepository.update(item);
  }

  Future<void> _deleteItem(ShoppingItem item) async {
    if (!_allItems.any((ShoppingItem i) => i.id == item.id)) {
      return;
    }
    setState(() {
      _allItems.removeWhere((ShoppingItem i) => i.id == item.id);
    });
    _undoItem = item;
    _toastController.show(
      FmToastSpec.undo(text: '"${item.name}" removed', onUndo: _undoDelete),
    );
    await _shoppingListRepository.delete(item.id);
  }

  Future<void> _undoDelete() async {
    final ShoppingItem? item = _undoItem;
    _undoItem = null;
    if (item == null) {
      return;
    }
    final ShoppingItem restored = await _shoppingListRepository.add(item);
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
      _applyReorder(dragged,
          categoryId: above.item.categoryId, afterItemId: above.item.id);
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
          targetCategory = _categories
              .firstWhere((Category c) => c.id == row.item.categoryId);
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
  Future<void> _applyReorder(ShoppingItem dragged,
      {required String categoryId, String? afterItemId}) async {
    final String originalCategoryId = dragged.categoryId;
    if (originalCategoryId == categoryId && dragged.id == afterItemId) {
      return;
    }
    setState(() {
      _allItems.removeWhere((ShoppingItem i) => i.id == dragged.id);
      dragged.categoryId = categoryId;
      if (afterItemId != null) {
        final int anchorIndex =
            _allItems.indexWhere((ShoppingItem i) => i.id == afterItemId);
        _allItems.insert(
            anchorIndex < 0 ? _allItems.length : anchorIndex + 1, dragged);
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
    await _shoppingListRepository.saveAll(_allItems);
  }

  void _openCategoryManagement() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CategoryManagementPage(
            services: widget.services, list: widget.list),
      ),
    );
  }

  void _openSettingsPage() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
          builder: (_) => SettingsPage(services: widget.services)),
    );
  }

  // Preserves exactly the option set the pre-migration `AppBar` exposed
  // (manage categories; designate/unlink Alexa voice list when owner +
  // signed in; delete list when owner; settings) — no new options added.
  // `danger: true` on "Delete list" is a styling correction, not a new
  // capability: it matches the prototype's `menuRowStyle(true)` red-danger
  // convention (`deleteActiveListFromMenu`), which the pre-migration
  // `PopupMenuItem` never applied. The prototype's share icon,
  // collaborators icon, and "Leave list" option (for a list shared *to*
  // this device) have no equivalent anywhere in this page today — not
  // added here either, since building that is a separate, larger feature
  // than swapping the nav bar's presentation. Flagged for the owner.
  List<FmTopNavBarMenuOption> _menuOptions() {
    return <FmTopNavBarMenuOption>[
      FmTopNavBarMenuOption(
          label: 'Manage categories', onSelect: _openCategoryManagement),
      if (_isOwner && _isSignedIn)
        FmTopNavBarMenuOption(
          label: _isDesignatedVoiceList
              ? 'Unlink Alexa voice list'
              : 'Set as Alexa voice list',
          onSelect: _isDesignatedVoiceList
              ? () => unawaited(_unlinkVoiceList())
              : () => unawaited(_designateVoiceList()),
        ),
      if (_isOwner)
        FmTopNavBarMenuOption(
            label: 'Delete list',
            danger: true,
            onSelect: () => unawaited(_deleteList())),
      FmTopNavBarMenuOption(label: 'Settings', onSelect: _openSettingsPage),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            FmTopNavBar(
              title: widget.list.name,
              showBackButton: true,
              onBack: () => Navigator.of(context).pop(),
              menuOptions: _menuOptions(),
            ),
            _progressBar(),
            Expanded(child: _body()),
            FmToastHost(controller: _toastController),
            _addItemBar(),
          ],
        ),
      ),
    );
  }

  Widget _progressBar() => FmShoppingProgressBar(progress: _progress);

  Widget _body() {
    return ValueListenableBuilder<ListItemSize>(
      valueListenable: widget.services.settingsService.itemSizeNotifier,
      // `ListItemSize`/`FmDensity` are both `{small, medium, large}` in the
      // same order (Settings > List item size drives both) — mapped by
      // index rather than duplicating the density lever.
      builder: (BuildContext context, ListItemSize itemSize, _) =>
          _bodyForSize(FmDensity.values[itemSize.index]),
    );
  }

  Widget _bodyForSize(FmDensity density) {
    if (_isLoading) {
      return const Center(
          child: CircularProgressIndicator(color: AppColors.primary));
    }

    if (_isListEmpty) {
      return const FmShoppingEmptyState();
    }

    final List<_Row> rows = _buildRows();
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: rows.length,
      onReorderItem: (int oldIndex, int newIndex) =>
          _handleReorder(rows, oldIndex, newIndex),
      onReorderStart: (int index) {
        final _Row row = rows[index];
        if (row is _ItemRow) {
          HapticFeedback.lightImpact();
        }
      },
      itemBuilder: (BuildContext context, int index) =>
          _buildRowWidget(rows[index], index, density),
      proxyDecorator: _dragProxyDecorator,
    );
  }

  /// Lifted-row look while a drag is in flight: 1.03 scale and a heavy drop
  /// shadow so the row visibly floats above its siblings (z-order is already
  /// handled by the reorderable list rendering the dragged tile in an
  /// overlay). `FmItemRow` itself renders unlifted (`lifted: false`) even
  /// for the row being dragged — this proxy is the only "picked up" visual,
  /// same split the pre-migration page used.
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
    for (final MapEntry<Category, List<ShoppingItem>> group
        in _groupedItems()) {
      rows.add(_HeaderRow(group.key, group.value.length));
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

  Widget _buildRowWidget(_Row row, int index, FmDensity density) {
    if (row is _HeaderRow) {
      return FmCategoryHeader(
        key: ValueKey<String>('header-${row.category.id}'),
        label: row.category.name,
        count: row.activeCount,
      );
    }
    if (row is _ItemRow) {
      return _itemRow(row.item, index, density,
          key: ValueKey<String>('item-${row.item.id}'));
    }
    if (row is _CheckedHeaderRow) {
      return FmCheckedSectionHeader(
        key: const ValueKey<String>('checked-header'),
        count: _checkedCount,
        expanded: _checkedSectionExpanded,
        onTap: () =>
            setState(() => _checkedSectionExpanded = !_checkedSectionExpanded),
      );
    }
    if (row is _CheckedNoticeRow) {
      return const FmAutoDeleteNotice(key: ValueKey<String>('checked-notice'));
    }
    if (row is _CheckedItemRow) {
      return _checkedItemRow(row.item, density,
          key: ValueKey<String>('checked-item-${row.item.id}'));
    }
    if (row is _EmptyNoticeRow) {
      return const FmAllDoneNotice(key: ValueKey<String>('empty-notice'));
    }
    return const SizedBox(key: ValueKey<String>('footer-spacer'), height: 16);
  }

  /// Combined "2 L"-style quantity+unit string `FmItemRow.qty` expects, or
  /// `null` when the item has neither.
  String? _qtyLabel(ShoppingItem item) {
    final String? qtyPart = item.quantity?.toInt().toString();
    final String? unitPart = item.unit;
    if (qtyPart == null && unitPart == null) {
      return null;
    }
    return <String>[
      if (qtyPart != null) qtyPart,
      if (unitPart != null) unitPart,
    ].join(' ');
  }

  /// Unpurchased item row — visuals from `FmItemRow`, every existing
  /// mechanic preserved exactly: swipe-to-check/delete is still the
  /// outer `Dismissible` (unchanged), drag-reorder (incl. the
  /// cross-category re-categorization `_handleReorder`/`_applyReorder`
  /// already implement) is still driven by the real
  /// `ReorderableListView` via `ReorderableDelayedDragStartListener`
  /// wrapped around `FmItemRow`'s grip through `wrapGrip` (see
  /// `item_row.dart`'s 2026-08-15 header), and single/double-tap is
  /// still the page's own 260ms-debounced `_handleNameSingleTap`/
  /// `_handleNameDoubleTap` wired straight through `onNameTap`/
  /// `onNameDoubleTap`.
  Widget _itemRow(ShoppingItem item, int index, FmDensity density,
      {required Key key}) {
    return Dismissible(
      key: key,
      background: _swipeBackground(
          alignEnd: false, color: AppColors.primary, symbol: '✓'),
      secondaryBackground: _swipeBackground(
          alignEnd: true, color: AppColors.danger, symbol: '✕'),
      confirmDismiss: (DismissDirection direction) async {
        if (direction == DismissDirection.startToEnd) {
          await _togglePurchased(item);
          return false; // Check-off: row stays, list re-groups on rebuild.
        }
        return true; // Delete: swipe left removes the row.
      },
      onDismissed: (_) => _deleteItem(item),
      child: FmItemRow(
        name: item.name,
        qty: _qtyLabel(item),
        note: item.note,
        density: density,
        struck: item.isStruck,
        onToggle: (_) => _togglePurchased(item),
        onNameTap: () => _handleNameSingleTap(item),
        onNameDoubleTap: () => _handleNameDoubleTap(item),
        wrapGrip: (Widget grip) => item.isPurchased
            ? grip
            : ReorderableDelayedDragStartListener(index: index, child: grip),
      ),
    );
  }

  Widget _swipeBackground(
      {required bool alignEnd, required Color color, required String symbol}) {
    return Container(
      color: color,
      alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Text(symbol,
          style: const TextStyle(
              color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
    );
  }

  /// Checked item row — reuses `FmItemRow(checked: true)`, which already
  /// hides the grip and struck-through-greens the name (`ItemRow.md` §2);
  /// swipe-to-delete stays the same `Dismissible` as before.
  Widget _checkedItemRow(ShoppingItem item, FmDensity density,
      {required Key key}) {
    return Dismissible(
      key: key,
      direction: DismissDirection.endToStart,
      background: _swipeBackground(
          alignEnd: true, color: AppColors.danger, symbol: '✕'),
      onDismissed: (_) => _deleteItem(item),
      child: FmItemRow(
        name: item.name,
        qty: _qtyLabel(item),
        note: item.note,
        density: density,
        checked: true,
        onToggle: (_) => _togglePurchased(item),
      ),
    );
  }

  Widget _addItemBar() {
    return FmAddItemBar(
      onSubmit: (String name, int quantity) =>
          unawaited(_commitAddItem(name, quantity)),
    );
  }
}
