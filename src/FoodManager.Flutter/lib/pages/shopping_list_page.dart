import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// Lifecycle of one background `fetchVoiceLinkStatus` attempt on this page.
/// Kept separate from local list data (`_isLoading`) so a network failure
/// here can never block the local-first render (FR-001, FR-002).
enum _VoiceLinkFetchState { idle, loading, failed }

/// Grouped-by-category shopping list for one [ShoppingList] — reached by
/// pushing from Lists Home (FR-003). Port of `Views/ShoppingListPage.xaml` +
/// `ShoppingListViewModel`.
class ShoppingListPage extends StatefulWidget {
  const ShoppingListPage({required this.services, required this.list, super.key});

  final AppServices services;
  final ShoppingList list;

  @override
  State<ShoppingListPage> createState() => _ShoppingListPageState();
}

class _ShoppingListPageState extends State<ShoppingListPage> with SingleTickerProviderStateMixin {
  final TextEditingController _addController = TextEditingController();

  late final ShoppingListRepository _shoppingListRepository =
      widget.services.shoppingListRepositoryFor(widget.list);

  List<ShoppingItem> _allItems = <ShoppingItem>[];
  List<Category> _categories = <Category>[];
  bool _isLoading = true;
  bool _checkedSectionExpanded = false;
  bool _isOwner = true;
  bool _isSignedIn = false;
  bool _isDesignatedVoiceList = false;
  _VoiceLinkFetchState _voiceLinkFetchState = _VoiceLinkFetchState.idle;
  // Tracked separately from `widget.list.householdId` (a `final` field on an
  // immutable snapshot) so designating a not-yet-shared list as the Alexa
  // voice list — which seeds a new household server-side, see
  // `HouseholdRepository.designateVoiceList` — is reflected immediately here
  // without needing to re-fetch and swap out `widget.list` itself.
  String? _householdId;

  Timer? _autoDeleteTimer;
  AutoDeleteMinutes _autoDeleteMinutes = AutoDeleteMinutes.ten;

  Timer? _toastTimer;
  String? _toastMessage;

  Timer? _undoTimer;
  ShoppingItem? _pendingUndoItem;
  late final AnimationController _undoCountdownController;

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
    // Created eagerly here (not as a `late final` field initializer) so it
    // always exists by the time dispose() runs — a page that's disposed
    // without ever deleting an item would otherwise lazily create (and
    // immediately need to dispose) a ticker on an already-deactivating widget.
    _undoCountdownController = AnimationController(vsync: this, duration: const Duration(seconds: 4));
    _load();
    // A shared list's real-time hub sync is a nice-to-have on top of the
    // local-first CRUD flow above, not a hard dependency — offline/unreachable
    // shouldn't surface as an unhandled async exception.
    unawaited(widget.services.connectHubFor(widget.list, _shoppingListRepository).catchError((_) {}));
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
    _toastTimer?.cancel();
    _undoTimer?.cancel();
    _undoCountdownController.dispose();
    _autoDeleteTimer?.cancel();
    for (final Timer timer in _pendingSingleTaps.values) {
      timer.cancel();
    }
    _addController.dispose();
    widget.services.shoppingHubClient.onListDeleted = null;
    widget.services.shoppingHubClient.onReconciled = null;
    unawaited(widget.services.disconnectHub());
    super.dispose();
  }

  Future<void> _load() async {
    final List<Category> allCategories = await widget.services.categoryRepository.getAll();
    final List<ShoppingItem> items = await _shoppingListRepository.getAll();
    final AutoDeleteMinutes autoDelete = await widget.services.settingsService.getAutoDeleteMinutes();
    await widget.services.settingsService.getListItemSize();
    final String deviceId = (await widget.services.householdRepository.read()).deviceId;
    final String? householdId = _householdId ?? widget.list.householdId;
    final bool isSignedIn = widget.services.googleSignInService.currentAccount != null;

    if (!mounted) {
      return;
    }
    // Local data renders immediately (FR-001) — the voice-link status check
    // below is a separate, unawaited background operation (FR-002) so a
    // network failure there can never leave `_isLoading` stuck at true.
    setState(() {
      _categories = orderCategoriesForList(allCategories, widget.list.categoryOrder);
      _allItems = items;
      _autoDeleteMinutes = autoDelete;
      _isOwner = widget.list.isOwnedByDevice(deviceId);
      _isSignedIn = isSignedIn;
      _householdId = householdId;
      _isLoading = false;
    });
    _startAutoDeleteSweep();
    if (isSignedIn && householdId != null) {
      unawaited(_loadVoiceLinkStatus(householdId));
    }
  }

  /// Background check of whether this list is the Alexa-designated one for
  /// its household (FR-002-FR-005). Failure (e.g. offline) is caught and
  /// reflected in [_voiceLinkFetchState] rather than propagating — the list
  /// itself stays fully usable regardless of the outcome (SC-002).
  Future<void> _loadVoiceLinkStatus(String householdId) async {
    setState(() => _voiceLinkFetchState = _VoiceLinkFetchState.loading);
    try {
      final String? idToken = await widget.services.googleSignInService.idToken();
      if (idToken == null) {
        if (!mounted) {
          return;
        }
        setState(() => _voiceLinkFetchState = _VoiceLinkFetchState.idle);
        return;
      }
      final VoiceLinkStatus status = await widget.services.householdRepository.fetchVoiceLinkStatus(idToken);
      if (!mounted) {
        return;
      }
      setState(() {
        _isDesignatedVoiceList = status.designatedHouseholdId == householdId;
        _voiceLinkFetchState = _VoiceLinkFetchState.idle;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _voiceLinkFetchState = _VoiceLinkFetchState.failed);
    }
  }

  /// Explains the failed background sync and offers Retry (FR-006, FR-007).
  /// Dismissing any other way (back button, tap outside) resolves via
  /// `showDialog`'s default null result, which the `else` branch below
  /// treats identically to "OK" (Clarification: dismissal == OK).
  Future<void> _showVoiceLinkFailureDialog() async {
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceCard,
        title: const Text("Couldn't check voice-link status", style: TextStyle(color: AppColors.textPrimary)),
        content: const Text(
          "We couldn't reach the server to check your Alexa voice-link status. This is usually just a "
          "connection problem — the rest of your list is unaffected.",
          style: TextStyle(color: AppColors.textMuted),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(dialogContext).pop('ok'), child: const Text('OK')),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop('retry'), child: const Text('Retry')),
        ],
      ),
    );
    if (!mounted) {
      return;
    }
    final String? householdId = _householdId;
    if (result == 'retry' && householdId != null) {
      unawaited(_loadVoiceLinkStatus(householdId));
    } else {
      setState(() => _voiceLinkFetchState = _VoiceLinkFetchState.idle);
    }
  }

  Future<void> _designateVoiceList() async {
    final String? idToken = await widget.services.googleSignInService.idToken();
    if (idToken == null || !mounted) {
      return;
    }
    final String householdId = await widget.services.householdRepository.designateVoiceList(idToken, widget.list.id);
    if (!mounted) {
      return;
    }
    setState(() {
      _householdId = householdId;
      _isDesignatedVoiceList = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('"${widget.list.name}" is now your Alexa voice list.')),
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
      SnackBar(content: Text('"${widget.list.name}" is no longer your Alexa voice list.')),
    );
  }

  /// Confirms, deletes this list, then pops back to Lists Home carrying the
  /// deleted list so it can offer an undo toast there (FR-018, Acceptance
  /// Scenario 2) — mirroring existing Item-deletion undo behavior.
  Future<void> _deleteList() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceCard,
        title: const Text('Delete this list?', style: TextStyle(color: AppColors.textPrimary)),
        content: const Text(
          "This list and all its items will be permanently removed.",
          style: TextStyle(color: AppColors.textMuted),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await widget.services.listRepository.delete(widget.list.id);
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(widget.list);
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
      await _shoppingListRepository.delete(item.id);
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
      final ShoppingItem added = await _shoppingListRepository.add(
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
    await _shoppingListRepository.delete(item.id);
  }

  Future<void> _undoDelete() async {
    final ShoppingItem? item = _pendingUndoItem;
    _clearPendingUndo();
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
    await _shoppingListRepository.saveAll(_allItems);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      appBar: AppBar(
        backgroundColor: AppColors.appBackground,
        title: Text(widget.list.name),
        actions: <Widget>[
          if (_voiceLinkFetchState == _VoiceLinkFetchState.loading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.textMuted),
              ),
            ),
          if (_voiceLinkFetchState == _VoiceLinkFetchState.failed)
            IconButton(
              icon: const Icon(Icons.sync_problem, color: AppColors.textMuted, size: 20),
              tooltip: "Couldn't check voice-link status",
              onPressed: _showVoiceLinkFailureDialog,
            ),
          PopupMenuButton<String>(
            onSelected: (String value) {
              if (value == 'manage-categories') {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => CategoryManagementPage(services: widget.services, list: widget.list),
                  ),
                );
              } else if (value == 'delete-list') {
                unawaited(_deleteList());
              } else if (value == 'designate-voice-list') {
                unawaited(_designateVoiceList());
              } else if (value == 'unlink-voice-list') {
                unawaited(_unlinkVoiceList());
              } else if (value == 'settings') {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(builder: (_) => SettingsPage(services: widget.services)),
                );
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              const PopupMenuItem<String>(value: 'manage-categories', child: Text('Manage categories')),
              if (_isOwner && _isSignedIn)
                PopupMenuItem<String>(
                  value: _isDesignatedVoiceList ? 'unlink-voice-list' : 'designate-voice-list',
                  child: Text(_isDesignatedVoiceList ? 'Unlink Alexa voice list' : 'Set as Alexa voice list'),
                ),
              if (_isOwner)
                const PopupMenuItem<String>(value: 'delete-list', child: Text('Delete list')),
              const PopupMenuItem<String>(value: 'settings', child: Text('Settings')),
            ],
          ),
        ],
      ),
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
    return ValueListenableBuilder<ListItemSize>(
      valueListenable: widget.services.settingsService.itemSizeNotifier,
      builder: (BuildContext context, ListItemSize itemSize, _) => _bodyForSize(itemSize.spec),
    );
  }

  Widget _bodyForSize(ItemSizeSpec spec) {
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
      itemBuilder: (BuildContext context, int index) => _buildRowWidget(rows[index], index, spec),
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

  Widget _buildRowWidget(_Row row, int index, ItemSizeSpec spec) {
    if (row is _HeaderRow) {
      return _categoryHeader(row.category, key: ValueKey<String>('header-${row.category.id}'));
    }
    if (row is _ItemRow) {
      return _itemRow(row.item, index, spec, key: ValueKey<String>('item-${row.item.id}'));
    }
    if (row is _CheckedHeaderRow) {
      return _checkedSectionHeader(key: const ValueKey<String>('checked-header'));
    }
    if (row is _CheckedNoticeRow) {
      return const DecoratedBox(
        key: ValueKey<String>('checked-notice'),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.borderSubtle, width: 1)),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Text('All checked items are auto deleted', style: TextStyle(fontSize: 12, color: AppColors.textFaint)),
        ),
      );
    }
    if (row is _CheckedItemRow) {
      return _checkedItemRow(row.item, spec, key: ValueKey<String>('checked-item-${row.item.id}'));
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
      decoration: const BoxDecoration(
        color: AppColors.appBackground,
        border: Border(bottom: BorderSide(color: AppColors.primary, width: 3)),
      ),
      child: Text(
        category.name.toUpperCase(),
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 1.2),
      ),
    );
  }

  Widget _itemRow(ShoppingItem item, int index, ItemSizeSpec spec, {required Key key}) {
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
            bottom: BorderSide(
              color: _draggingItemId == item.id ? Colors.transparent : AppColors.borderSubtle,
              width: 1,
            ),
          ),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                width: 3,
                color: item.isPurchased ? Colors.transparent : AppColors.primary,
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(13, spec.verticalPadding, 16, spec.verticalPadding),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      _checkbox(item, spec),
                      SizedBox(width: spec.gap),
                      Expanded(child: _itemLabels(item, spec)),
                      _dragHandle(item, index),
                    ],
                  ),
                ),
              ),
            ],
          ),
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

  Widget _checkbox(ShoppingItem item, ItemSizeSpec spec) {
    return GestureDetector(
      onTap: () => _togglePurchased(item),
      child: Container(
        width: spec.checkboxSize,
        height: spec.checkboxSize,
        margin: const EdgeInsets.only(left: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: item.isPurchased ? AppColors.primary : Colors.transparent,
          border: Border.all(color: item.isPurchased ? AppColors.primary : AppColors.borderStrong, width: 2),
        ),
        child: item.isPurchased
            ? Text('✓', style: TextStyle(color: AppColors.onAccentText, fontSize: spec.checkboxSize * 0.5))
            : null,
      ),
    );
  }

  Widget _itemLabels(ShoppingItem item, ItemSizeSpec spec) {
    final bool struckLook = item.isStruck || item.isPurchased;
    final Color textColor = item.isPurchased
        ? AppColors.textMuted
        : (item.isStruck ? AppColors.textStruck : AppColors.textPrimary);
    final TextDecoration? decoration = struckLook ? TextDecoration.lineThrough : null;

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
              Text(
                item.name,
                style: TextStyle(
                  fontSize: spec.nameFontSize,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                  decoration: decoration,
                  decorationColor: AppColors.primary,
                  decorationThickness: 2,
                ),
              ),
              if (item.quantity != null) ...<Widget>[
                const SizedBox(width: 8),
                Text(
                  '${item.quantity!.toInt()}',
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
            Text(
              item.note!,
              style: TextStyle(
                fontSize: spec.noteFontSize,
                color: textColor,
                decoration: decoration,
                decorationColor: AppColors.primary,
                decorationThickness: 2,
              ),
            ),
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
        child: Center(child: Text('⠿', style: TextStyle(fontSize: 24, color: AppColors.textFaintest))),
      ),
    );
  }

  Widget _checkedSectionHeader({required Key key}) {
    return GestureDetector(
      key: key,
      onTap: () => setState(() => _checkedSectionExpanded = !_checkedSectionExpanded),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.appBackground,
          border: Border(bottom: BorderSide(color: AppColors.borderSubtle, width: 1)),
        ),
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '($_checkedCount) ${_checkedSectionExpanded ? 'Hide' : 'Show'} checked items',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(width: 6),
              Text(_checkedSectionExpanded ? '˄' : '˅', style: const TextStyle(color: AppColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _checkedItemRow(ShoppingItem item, ItemSizeSpec spec, {required Key key}) {
    return Dismissible(
      key: key,
      direction: DismissDirection.endToStart,
      background: _swipeBackground(alignEnd: true, color: AppColors.danger, symbol: '✕'),
      onDismissed: (_) => _deleteItem(item),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.appBackground,
          border: Border(bottom: BorderSide(color: AppColors.borderSubtle, width: 1)),
        ),
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: spec.verticalPadding),
        child: Row(
          children: <Widget>[
            GestureDetector(
              onTap: () => _togglePurchased(item),
              child: Container(
                width: spec.checkboxSize,
                height: spec.checkboxSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.primary, border: Border.all(color: AppColors.primary, width: 2)),
                child: Text('✓', style: TextStyle(color: AppColors.onAccentText, fontSize: spec.checkboxSize * 0.5)),
              ),
            ),
            SizedBox(width: spec.gap),
            Expanded(
              child: Text(
                item.name,
                style: TextStyle(fontSize: spec.nameFontSize, color: AppColors.textMuted, decoration: TextDecoration.lineThrough),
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
      decoration: const BoxDecoration(
        color: AppColors.appBackground,
        border: Border(top: BorderSide(color: AppColors.borderStrong, width: 1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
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
                style: const TextStyle(color: Colors.white, fontSize: 15),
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
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeInOut,
              width: 56,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: canAdd ? AppColors.primary : AppColors.addDisabled,
                borderRadius: BorderRadius.circular(9999),
              ),
              child: const CustomPaint(size: Size(22, 22), painter: _PlusIconPainter()),
            ),
          ),
        ],
      ),
    );
  }
}

/// Two-stroke plus glyph: 22x22, stroke #181a20, stroke-width 2.4, round caps/joins.
class _PlusIconPainter extends CustomPainter {
  const _PlusIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.onAccentText
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Offset center = Offset(size.width / 2, size.height / 2);
    canvas.drawLine(Offset(center.dx, 0), Offset(center.dx, size.height), paint);
    canvas.drawLine(Offset(0, center.dy), Offset(size.width, center.dy), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
