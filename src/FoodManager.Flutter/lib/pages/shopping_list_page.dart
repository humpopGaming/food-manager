import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../design/design.dart';
import '../models/category.dart';
import '../models/category_correction.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import '../services/alexa_connection_service.dart'
    show DrawerAlexaState, drawerAlexaState, friendlyAlexaError;
import '../services/analytics_service.dart' show AnalyticsEntryPoint;
import '../services/app_services.dart';
import '../services/duplicate_item_exception.dart';
import '../services/household_repository.dart';
import '../services/invite_service.dart' show InviteResult;
import '../services/list_repository.dart';
import '../services/membership_service.dart';
import '../services/session_token_store.dart' show ConnectEntryPoint;
import '../services/settings_service.dart';
import '../services/shopping_list_repository.dart';
import '../theme.dart';
import 'alexa_connect_launcher.dart';
import 'category_management_page.dart';
import 'settings_page.dart';

FmDensity _densityFor(ListItemSize size) => FmDensity.values[size.index];

/// A single row in the flattened, reorderable shopping-list view.
sealed class _Row {
  const _Row();
}

class _HeaderRow extends _Row {
  const _HeaderRow(this.category, {required this.count});
  final Category category;

  /// Active (unchecked) item count in this category — rendered as
  /// [FmCategoryHeader]'s "N items" pill (STITCH-HANDOVER.md §2.3).
  final int count;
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
  const ShoppingListPage({required this.services, required this.list, this.onDeleted, super.key});

  final AppServices services;
  final ShoppingList list;

  /// Invoked with the deleted list instead of `Navigator.pop`ping it, when
  /// this page is shown as tab content inside `RootShellPage` rather than
  /// pushed onto the app `Navigator` (there's no route to pop back to).
  /// When null, falls back to the original `Navigator.of(context).pop(list)`
  /// so pages/tests that still push this directly are unaffected.
  final ValueChanged<ShoppingList>? onDeleted;

  @override
  State<ShoppingListPage> createState() => _ShoppingListPageState();
}

class _ShoppingListPageState extends State<ShoppingListPage> with SingleTickerProviderStateMixin {
  late final ShoppingListRepository _shoppingListRepository =
      widget.services.shoppingListRepositoryFor(widget.list);

  List<ShoppingItem> _allItems = <ShoppingItem>[];
  List<Category> _categories = <Category>[];
  bool _isLoading = true;
  bool _checkedSectionExpanded = false;
  // App redesign (Stitch, spec 014): category filter chips, new to this
  // screen (see tasks.md gap analysis) — defaults to "All", matching the
  // screen's previous (implicit, unfiltered) behaviour.
  CategoryFilter _categoryFilter = const CategoryFilter.all();
  bool _isOwner = true;
  String _deviceId = '';
  // Bound to the single AlexaConnectionService notifier (spec 012, research.md §7) — this page
  // never fetches Alexa state independently.
  VoiceLinkStatus? _alexaStatus;
  // Tracked separately from `widget.list.householdId` (a `final` field on an
  // immutable snapshot) so designating a not-yet-shared list as the Alexa
  // voice list — which seeds a new household server-side, see
  // `HouseholdRepository.designateVoiceList` — is reflected immediately here
  // without needing to re-fetch and swap out `widget.list` itself.
  String? _householdId;

  /// Member count for [_listHouseholdId], refreshed in the background after
  /// `_load()` (spec 016, FR-008) — gates the AppBar's collaborators icon.
  int? _memberCount;

  Timer? _autoDeleteTimer;
  AutoDeleteMinutes _autoDeleteMinutes = AutoDeleteMinutes.ten;

  Timer? _toastTimer;
  String? _toastMessage;

  Timer? _undoTimer;
  ShoppingItem? _pendingUndoItem;
  late final AnimationController _undoCountdownController;

  // STITCH-HANDOVER.md §3.1: the List Options popover anchors below-right
  // of this "⋮" button rather than sliding up as a bottom sheet.
  final GlobalKey _listOptionsButtonKey = GlobalKey();

  final Map<String, Timer> _pendingSingleTaps = <String, Timer>{};
  static const Duration _doubleTapWindow = Duration(milliseconds: 260);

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
    _alexaStatus = widget.services.alexaConnectionService.status.value;
    widget.services.alexaConnectionService.status.addListener(_onAlexaStatusChanged);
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
    widget.services.alexaConnectionService.status.removeListener(_onAlexaStatusChanged);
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
    // Re-read this list's own categoryOrder from disk rather than trusting
    // `widget.list.categoryOrder` — a snapshot taken when this page was
    // pushed. Manage Categories persists a reorder to a freshly
    // deserialized copy of the list (ListRepository.setCategoryOrder), so
    // `widget.list` itself never sees that change in place; without this
    // re-fetch, returning from Manage Categories after a reorder left the
    // shopping list showing the stale order until a full app restart
    // (spec 015, US1).
    final List<String> categoryOrder = (await widget.services.listRepository.getById(widget.list.id)).categoryOrder;

    if (!mounted) {
      return;
    }
    // Local data renders immediately (FR-001) — the voice-link status check
    // below is a separate, unawaited background operation (FR-002) so a
    // network failure there can never leave `_isLoading` stuck at true.
    setState(() {
      _categories = orderCategoriesForList(allCategories, categoryOrder);
      _allItems = items;
      _autoDeleteMinutes = autoDelete;
      _isOwner = widget.list.isOwnedByDevice(deviceId);
      _deviceId = deviceId;
      _householdId = householdId;
      _isLoading = false;
    });
    _startAutoDeleteSweep();
    // Best-effort refresh of the single source of truth; a failure leaves the last-known status
    // marked stale (FR-028) — the list itself stays fully usable regardless (SC-002).
    unawaited(widget.services.alexaConnectionService.refresh());
    if (householdId != null) {
      unawaited(_refreshMemberCount(householdId));
    }
  }

  Future<void> _refreshMemberCount(String householdId) async {
    final List<MembershipInfo> members = await widget.services.membershipService.getMembers(householdId);
    if (mounted) {
      setState(() => _memberCount = members.length);
    }
  }

  void _onAlexaStatusChanged() {
    if (mounted) {
      setState(() => _alexaStatus = widget.services.alexaConnectionService.status.value);
    }
  }

  /// This list's household GUID, or null if it has never been shared (and so can't be Alexa's
  /// designated list).
  String? get _listHouseholdId => _householdId ?? widget.list.householdId;

  DrawerAlexaState get _drawerAlexaState => drawerAlexaState(_alexaStatus, _listHouseholdId);

  Future<void> _connectToAlexa() => launchAlexaConnectFlow(
        context,
        services: widget.services,
        entryPoint: ConnectEntryPoint.list,
        originatingListId: widget.list.householdId ?? widget.list.id,
        originatingListName: widget.list.name,
        onNeedsVoiceList: () async {
          if (mounted) await _designateVoiceList();
        },
      );

  Future<void> _designateVoiceList() async {
    try {
      final String householdId = await widget.services.alexaConnectionService
          .designateVoiceList(widget.list.id, from: AnalyticsEntryPoint.listDrawer);
      if (!mounted) return;
      setState(() => _householdId = householdId);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${widget.list.name}" is now your Alexa voice list.')),
      );
    } catch (e) {
      _showAlexaError(e);
    }
  }

  Future<void> _unlinkVoiceList() async {
    try {
      await widget.services.alexaConnectionService.stopUsingVoiceList(from: AnalyticsEntryPoint.listDrawer);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${widget.list.name}" is no longer your Alexa voice list.')),
      );
    } catch (e) {
      _showAlexaError(e);
    }
  }

  void _showAlexaError(Object e) {
    final String msg = friendlyAlexaError(e, where: 'ShoppingListPage/Alexa');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Confirms, deletes this list, then pops back to Lists Home carrying the
  /// deleted list so it can offer an undo toast there (FR-018, Acceptance
  /// Scenario 2) — mirroring existing Item-deletion undo behavior.
  Future<void> _deleteList() async {
    // App redesign (Stitch, spec 014): centered card, not the old
    // AlertDialog — see destructive_confirm_dialog.dart's header. No
    // confirmation checkbox, matching Stitch's own already-settled decision
    // for this screen.
    final bool? confirmed = await showFmDestructiveConfirmDialog(
      context,
      icon: Icons.delete_outline,
      title: 'Delete "${widget.list.name}"?',
      message: 'Are you sure you want to delete this list? This action cannot be undone.',
      confirmLabel: 'Yes, Delete List',
      cancelLabel: 'Keep List (Cancel)',
    );
    if (confirmed != true) {
      return;
    }
    await widget.services.listRepository.delete(widget.list.id);
    if (!mounted) {
      return;
    }
    if (widget.onDeleted != null) {
      widget.onDeleted!(widget.list);
    } else {
      Navigator.of(context).pop(widget.list);
    }
  }

  /// Opens the real collaborators sheet (spec 016, US2). See
  /// `ListsHomePage._openCollaborators` for the twin implementation — both
  /// pages open the same stateless `FmCollaboratorsSheet` against the same
  /// `MembershipService`, just from different entry points.
  Future<void> _openCollaborators() async {
    final String? householdId = _listHouseholdId;
    if (householdId == null) {
      return;
    }
    List<MembershipInfo> members = await widget.services.membershipService.getMembers(householdId);
    if (!mounted) {
      return;
    }

    Future<void> showNeedsConnection(BuildContext context) async {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No network connection — try again once you\'re back online.')),
        );
      }
    }

    await showFmBottomSheet<void>(
      context,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          return FmCollaboratorsSheet(
            people: members
                .map((MembershipInfo m) =>
                    FmCollaboratorPerson(id: m.deviceId, label: m.label, isOwner: m.isOwner, joinedAt: m.joinedAt))
                .toList(),
            viewerDeviceId: _deviceId,
            viewerIsOwner: _isOwner,
            onRemovePerson: (FmCollaboratorPerson person) async {
              try {
                await widget.services.membershipService.removeMember(householdId, person.id);
                members = members.where((MembershipInfo m) => m.deviceId != person.id).toList();
                setSheetState(() {});
              } on MembershipOfflineException {
                if (context.mounted) {
                  await showNeedsConnection(context);
                }
              }
            },
            onLeave: (FmCollaboratorPerson person) async {
              try {
                await widget.services.membershipService.leave(householdId);
                if (context.mounted) {
                  Navigator.of(context).maybePop();
                }
              } on MembershipOfflineException {
                if (context.mounted) {
                  await showNeedsConnection(context);
                }
              }
            },
          );
        },
      ),
    );
    unawaited(_refreshMemberCount(householdId));
  }

  /// Opens the Share Shopping List sheet (STITCH-HANDOVER.md §6) — owner
  /// only, generates a fresh invite and previews current collaborators via
  /// [_loadShareCollaborators]. `share_plus`/clipboard side effects (the
  /// actual "Text"/"WhatsApp"/"Copy" behavior) live here, not on the
  /// design-system widget, matching `FmCollaboratorsSheet`'s own
  /// caller-owns-persistence/side-effects split.
  Future<void> _openShareList() async {
    await showFmShareListSheet(
      context,
      listName: widget.list.name,
      viewerDeviceId: _deviceId,
      generateInvite: (String recipientName) async {
        final InviteResult result =
            await widget.services.inviteService.generateInvite(widget.list.id, recipientName);
        return FmShareInviteResult(code: result.inviteCode, expiresAt: result.expiresAt);
      },
      loadCollaborators: _loadShareCollaborators,
      onShareText: (String code) => unawaited(_shareInviteCode(code)),
      onShareWhatsApp: (String code) => unawaited(_shareInviteCode(code)),
      onCopyCode: (String code) => unawaited(Clipboard.setData(ClipboardData(text: code))),
    );
  }

  /// `share_plus` opens the OS share sheet with whatever apps (Messages,
  /// WhatsApp, etc.) the user has installed — same as the retired page's
  /// own `_shareVia`, there's no way to target a specific app directly, so
  /// both the "Text / SMS" and "WhatsApp" quick-share buttons funnel here.
  Future<void> _shareInviteCode(String code) async {
    unawaited(SharePlus.instance.share(
      ShareParams(text: 'Join my Food Manager list — use code $code to join.'),
    ));
  }

  /// Loads the collaborators preview embedded in the share sheet. Re-reads
  /// the list from disk (rather than trusting `_listHouseholdId`, which may
  /// still be `null` the very first time this list is ever shared, before
  /// this page's own state has picked up the household `generateInvite`
  /// just established) so the preview reflects reality even on a first
  /// share — falls back to a single locally-known "You" row when no
  /// household exists yet at all. Network/offline failures are already
  /// handled gracefully one layer down by `MembershipService.getMembers`
  /// (falls back to its last-known-good cache — see its own doc comment);
  /// this method adds nothing on top beyond passing that through, so a slow
  /// or absent connection degrades to stale-but-present data, never a hang
  /// or a crash.
  Future<List<FmCollaboratorPerson>> _loadShareCollaborators() async {
    final ShoppingList current = await widget.services.listRepository.getById(widget.list.id);
    final String? householdId = current.householdId;
    if (householdId != null && householdId != _householdId) {
      if (mounted) {
        setState(() => _householdId = householdId);
      }
    }
    if (householdId == null) {
      return <FmCollaboratorPerson>[
        FmCollaboratorPerson(id: _deviceId, label: 'You', isOwner: true, joinedAt: DateTime.now()),
      ];
    }
    final List<MembershipInfo> members = await widget.services.membershipService.getMembers(householdId);
    unawaited(_refreshMemberCount(householdId));
    return members
        .map((MembershipInfo m) =>
            FmCollaboratorPerson(id: m.deviceId, label: m.label, isOwner: m.isOwner, joinedAt: m.joinedAt))
        .toList();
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
      if (!_categoryFilter.isAll && _categoryFilter.categoryId != category.id) {
        continue;
      }
      final List<ShoppingItem> items =
          _allItems.where((ShoppingItem i) => !i.isPurchased && i.categoryId == category.id).toList();
      if (items.isNotEmpty) {
        result.add(MapEntry<Category, List<ShoppingItem>>(category, items));
      }
    }
    return result;
  }

  /// Active (unchecked) item count per category — for the filter chips'
  /// counts, unaffected by [_categoryFilter] itself (a chip always shows
  /// its own category's true count, not the filtered one).
  Map<String, int> _activeCountsByCategory() {
    final Map<String, int> counts = <String, int>{};
    for (final ShoppingItem item in _allItems) {
      if (!item.isPurchased) {
        counts[item.categoryId] = (counts[item.categoryId] ?? 0) + 1;
      }
    }
    return counts;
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

  /// [rawQuantity] is expected to be [FmAddItemBar]'s already-coerced whole
  /// number (min 1, default 1 — spec 015 US3, FR-008/FR-009): every item
  /// added from here on always carries a quantity, so it's always shown on
  /// its row (`_qtyLabel` already renders whenever `quantity != null`,
  /// unchanged). Floored again here, not just trusted from the caller
  /// (pre-landing review) — this method's own invariant shouldn't depend on
  /// every future caller re-deriving the same floor.
  Future<void> _commitAddItem(String rawName, int rawQuantity) async {
    final String raw = rawName.trim();
    if (raw.isEmpty) {
      return;
    }
    final String name = raw[0].toUpperCase() + raw.substring(1);
    final int quantity = rawQuantity < 1 ? 1 : rawQuantity;
    final String categoryId = await widget.services.aiCategorizationService.suggestCategory(name, _categories);

    try {
      final ShoppingItem added = await _shoppingListRepository.add(
        ShoppingItem(
          id: '',
          name: name,
          categoryId: categoryId,
          quantity: quantity.toDouble(),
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
    final String originalCategoryId = item.categoryId;
    await showFmEditItemSheet(
      context,
      listName: widget.list.name,
      name: item.name,
      categoryId: item.categoryId,
      categories: _categories
          .map((Category c) => FmEditItemCategoryOption(id: c.id, name: c.name, icon: c.icon ?? categoryIconFor(c.name)))
          .toList(),
      quantity: item.quantity,
      unit: item.unit,
      note: item.note,
      onDone: (FmEditItemSheetResult result) async {
        setState(() {
          item.name = result.name;
          item.categoryId = result.categoryId;
          item.quantity = result.quantity;
          item.unit = result.unit;
          item.note = result.note;
        });
        await _shoppingListRepository.update(item);
        // Recategorising via the selector is the same user intent as
        // drag-to-recategorise ("this item belongs in category X") — record
        // it the same way, only when the category actually changed (spec
        // 015 US2, FR-004/FR-005).
        if (result.categoryId != originalCategoryId) {
          await widget.services.correctionService.record(
            CategoryCorrection(
              itemName: item.name,
              originalCategoryId: originalCategoryId,
              correctedCategoryId: result.categoryId,
              timestamp: DateTime.now().toUtc(),
            ),
          );
        }
      },
      onDelete: () => _deleteItem(item),
    );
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

  /// The Alexa four-state matrix (FR-024), as a single option row — Stitch's
  /// "LIST OPTIONS" sheet shows one "Connect Alexa" row (badge "VOICE"),
  /// not a multi-item menu, so each state maps to that one row's
  /// title/description/action rather than a variable-length list. `null`
  /// when the current state has nothing for this device to do (e.g.
  /// non-owner viewing `thisList`/`otherList`/`noListChosen`).
  FmListOptionRow? _alexaOptionRow() {
    // STITCH-HANDOVER.md §3.2: `graphic_eq` (Flutter's `Icons.graphic_eq`),
    // secondary-tinted badge, and a trailing `link` glyph instead of the
    // default chevron — not `mic_none`/chevron like every other row.
    switch (_drawerAlexaState) {
      case DrawerAlexaState.notConnected:
        return FmListOptionRow(
          icon: Icons.graphic_eq,
          title: 'Connect Alexa',
          description: 'Voice sync & additions',
          badge: 'VOICE',
          tint: FmListOptionTint.secondary,
          trailingIcon: Icons.link,
          onTap: () => unawaited(_connectToAlexa()),
        );
      case DrawerAlexaState.thisList:
        return _isOwner
            ? FmListOptionRow(
                icon: Icons.graphic_eq,
                title: 'Stop using this list for Alexa',
                description: 'Voice sync & additions',
                badge: 'VOICE',
                tint: FmListOptionTint.secondary,
                trailingIcon: Icons.link,
                onTap: () => unawaited(_unlinkVoiceList()),
              )
            : null;
      case DrawerAlexaState.otherList:
        return _isOwner
            ? FmListOptionRow(
                icon: Icons.graphic_eq,
                title: 'Use this list instead',
                description: 'Voice sync & additions',
                badge: 'VOICE',
                tint: FmListOptionTint.secondary,
                trailingIcon: Icons.link,
                onTap: () => unawaited(_designateVoiceList()),
              )
            : null;
      case DrawerAlexaState.noListChosen:
        return _isOwner
            ? FmListOptionRow(
                icon: Icons.graphic_eq,
                title: 'Use this list for Alexa',
                description: 'Voice sync & additions',
                badge: 'VOICE',
                tint: FmListOptionTint.secondary,
                trailingIcon: Icons.link,
                onTap: () => unawaited(_designateVoiceList()),
              )
            : null;
    }
  }

  /// App redesign (Stitch, spec 014): replaces the old `PopupMenuButton`
  /// overflow menu with Stitch's "LIST OPTIONS" sheet (icon + title +
  /// description rows, a separated destructive row) — see
  /// list_options_sheet.dart's header.
  Future<void> _openListOptions() async {
    final int activeCount = _allItems.where((ShoppingItem i) => !i.isPurchased).length;
    final FmListOptionRow? alexaRow = _alexaOptionRow();
    await showFmListOptionsSheet(
      context,
      anchorKey: _listOptionsButtonKey,
      itemCount: activeCount,
      rows: <FmListOptionRow>[
        FmListOptionRow(
          icon: Icons.category_outlined,
          title: 'Manage Categories',
          description: 'Organize & custom aisles',
          onTap: () => unawaited(
            Navigator.of(context)
                .push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => CategoryManagementPage(services: widget.services, list: widget.list),
                  ),
                )
                // The pushed page may have reordered (or renamed/added/
                // deleted) categories — reload so this page reflects it the
                // instant it regains focus, not just on next launch.
                .then((_) => unawaited(_load())),
          ),
        ),
        if (_isOwner)
          FmListOptionRow(
            icon: Icons.ios_share,
            title: 'Share List',
            description: 'Invite with a 5-digit code',
            onTap: () => unawaited(_openShareList()),
          ),
        if (alexaRow != null) alexaRow,
        FmListOptionRow(
          icon: Icons.settings_outlined,
          title: 'Settings',
          description: 'Row density & preferences',
          tint: FmListOptionTint.tertiary,
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => SettingsPage(services: widget.services)),
          ),
        ),
      ],
      destructiveRow: _isOwner
          ? FmListOptionRow(
              icon: Icons.delete_outline,
              title: 'Delete List',
              description: 'Archive or remove permanently',
              destructive: true,
              onTap: () => unawaited(_deleteList()),
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    // App redesign round 2 (Stitch, spec 014): this screen renders light
    // regardless of the app's ambient (dark) theme — see tasks.md "Round 2"
    // for why this is scoped to a local `Theme` wrapper rather than a global
    // flip. Every color below reads `context.fmColors` (resolved against
    // this wrapper's `FmAppTheme.light()`), not the raw `AppColors.*`
    // constants the rest of the still-dark app uses.
    return Theme(
      data: FmAppTheme.light(),
      child: Builder(
        builder: (BuildContext context) => Scaffold(
          backgroundColor: context.fmColors.canvas,
          appBar: AppBar(
            backgroundColor: context.fmColors.canvas,
            // STITCH-HANDOVER.md §2.1 / nav-model decision (2026-09-15): this
            // page is now tab-0 content inside `RootShellPage`'s
            // `IndexedStack` rather than a pushed route — the "My Lists"
            // bottom-nav tab returns to Lists Home, so there is no back
            // arrow to imply.
            automaticallyImplyLeading: false,
            title: _brandedTitle(context),
            actions: <Widget>[
              if (_alexaStatus?.isStale ?? false)
                IconButton(
                  icon: Icon(Icons.sync_problem, color: context.fmColors.textSecondary, size: 20),
                  tooltip: "Couldn't refresh Alexa status — tap to retry",
                  onPressed: () => widget.services.alexaConnectionService.refresh(),
                ),
              // FR-008: only once the list actually has someone besides its
              // owner on it — any member (not just the owner) can view who else
              // is on the list.
              if ((_memberCount ?? 0) > 1)
                IconButton(
                  icon: Icon(Icons.people, color: context.fmColors.textSecondary, size: 20),
                  tooltip: 'Shared with',
                  onPressed: () => unawaited(_openCollaborators()),
                ),
              IconButton(
                key: _listOptionsButtonKey,
                icon: const Icon(Icons.more_vert),
                tooltip: 'List options',
                onPressed: () => unawaited(_openListOptions()),
              ),
            ],
          ),
          body: SafeArea(
            child: Stack(
              children: <Widget>[
                Column(
                  children: <Widget>[
                    _progressBar(context),
                    if (!_isLoading && !_isListEmpty) _categoryFilterChips(),
                    Expanded(child: _body()),
                    _toastOrUndoBar(context),
                  ],
                ),
                // STITCH-HANDOVER.md §2.5: a floating dock hovering above
                // the page's own bottom edge, not a bar in the Column's own
                // flow — see `FmAddItemBar`'s header.
                Positioned(left: 0, right: 0, bottom: 0, child: _addItemBar()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Stitch's branded header structure (logo glyph + small eyebrow label +
  /// title), carried over with the app's own identity rather than Stitch's
  /// "Sprout Shopping Logo" / "SPROUT MARKET" placeholder branding (see
  /// tasks.md T-SL-13) — the eyebrow reads "FOOD MANAGER".
  ///
  /// Nav-model decision (2026-09-15, STITCH-HANDOVER.md §2.1): the title is
  /// the literal static string "My Lists", matching Stitch exactly, not this
  /// list's own name — this page no longer has a back arrow (see
  /// `automaticallyImplyLeading: false` above); the "My Lists" bottom-nav tab
  /// is how a user returns to Lists Home instead. The logo stays a
  /// code-drawn glyph rather than Stitch's generated PNG asset — bundling
  /// that Google-hosted image is a separate decision, not made here.
  Widget _brandedTitle(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: context.fmColors.green, borderRadius: BorderRadius.circular(8)),
          child: Icon(Icons.eco, size: 18, color: context.fmColors.checkGlyph),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'FOOD MANAGER',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: context.fmColors.primary,
                ),
              ),
              Text(
                'My Lists',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: context.fmColors.onSurface),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _progressBar(BuildContext context) {
    // Real Stitch markup (STITCH-HANDOVER.md, `shopping-list.html`): a
    // `surface-container-low` track with a `secondary-container` fill, not
    // the brand green.
    return SizedBox(
      height: 3,
      child: Stack(
        children: <Widget>[
          Container(color: context.fmColors.surfaceContainerLow),
          AnimatedFractionallySizedBox(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
            widthFactor: _progress.clamp(0, 1),
            child: Container(color: context.fmColors.secondaryContainer),
          ),
        ],
      ),
    );
  }

  Widget _categoryFilterChips() {
    return FmCategoryFilterChips(
      categories: _categories,
      counts: _activeCountsByCategory(),
      totalCount: _allItems.where((ShoppingItem i) => !i.isPurchased).length,
      selected: _categoryFilter,
      onSelect: (CategoryFilter filter) => setState(() => _categoryFilter = filter),
    );
  }

  Widget _body() {
    return ValueListenableBuilder<ListItemSize>(
      valueListenable: widget.services.settingsService.itemSizeNotifier,
      builder: (BuildContext context, ListItemSize itemSize, _) => _bodyForSize(context, itemSize),
    );
  }

  Widget _bodyForSize(BuildContext context, ListItemSize itemSize) {
    if (_isLoading) {
      return Center(child: CircularProgressIndicator(color: context.fmColors.green));
    }

    if (_isListEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 80),
          child: RichText(
            textAlign: TextAlign.center,
            text: TextSpan(
              style: TextStyle(fontSize: 40, fontWeight: FontWeight.bold, color: context.fmColors.textPrimary),
              children: <InlineSpan>[
                const TextSpan(text: 'Nothing to grab'),
                TextSpan(text: '.', style: TextStyle(color: context.fmColors.green)),
              ],
            ),
          ),
        ),
      );
    }

    final List<_Row> rows = _buildRows();
    final FmDensity density = _densityFor(itemSize);
    return FmReorderableRowList(
      itemCount: rows.length,
      canDrag: (int i) => rows[i] is _ItemRow,
      canDropAt: (int i) => rows[i] is _ItemRow || rows[i] is _HeaderRow,
      onDragStarted: (_) => HapticFeedback.lightImpact(),
      // `_handleReorder`/`_applyReorder` are byte-for-byte unchanged from
      // before this migration (spec 010 contract C-1/D5) — the engine emits
      // (oldIndex, newIndex) in the exact convention these already expect.
      onReorder: (int oldIndex, int newIndex) => _handleReorder(rows, oldIndex, newIndex),
      itemBuilder: (BuildContext context, int index, FmRowDrag drag) =>
          _buildRowWidget(context, rows[index], drag, density),
    );
  }

  List<_Row> _buildRows() {
    final List<_Row> rows = <_Row>[];
    for (final MapEntry<Category, List<ShoppingItem>> group in _groupedItems()) {
      rows.add(_HeaderRow(group.key, count: group.value.length));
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

  Widget _buildRowWidget(BuildContext context, _Row row, FmRowDrag drag, FmDensity density) {
    if (row is _HeaderRow) {
      // Non-draggable but very much in-flow: without `FmRowDisplacement`
      // here, this header stayed frozen at its original screen position
      // for the whole drag whenever it sat between a dragged item's origin
      // and target, producing a blank gap (or a stranded one closing the
      // origin category) and letting displaced items land on the wrong
      // side of it in paint order. See reorderable_row_list.dart's
      // `_dragFor`/`FmRowDisplacement` for the full fix.
      return FmRowDisplacement(
        key: ValueKey<String>('header-${row.category.id}'),
        drag: drag,
        // STITCH-HANDOVER.md §2.4: no shared bordered/rounded "tray" box
        // around a category's header + items — just plain gap spacing
        // (`gap-5` between category groups in the real markup).
        child: Padding(
          padding: const EdgeInsets.only(top: 20),
          child: FmCategoryHeader(
            label: row.category.name,
            icon: row.category.icon ?? categoryIconFor(row.category.name),
            count: row.count,
          ),
        ),
      );
    }
    if (row is _ItemRow) {
      return _itemRow(
        context,
        row.item,
        drag,
        density,
        key: ValueKey<String>('item-${row.item.id}'),
      );
    }
    if (row is _CheckedHeaderRow) {
      return FmRowDisplacement(
        key: const ValueKey<String>('checked-header'),
        drag: drag,
        child: _checkedSectionHeader(context),
      );
    }
    if (row is _CheckedNoticeRow) {
      return FmRowDisplacement(
        key: const ValueKey<String>('checked-notice'),
        drag: drag,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: context.fmColors.borderSubtle, width: 1)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Text('All checked items are auto deleted', style: TextStyle(fontSize: 12, color: context.fmColors.textFaint)),
          ),
        ),
      );
    }
    if (row is _CheckedItemRow) {
      return _checkedItemRow(context, row.item, density, key: ValueKey<String>('checked-item-${row.item.id}'));
    }
    if (row is _EmptyNoticeRow) {
      return FmRowDisplacement(
        key: const ValueKey<String>('empty-notice'),
        drag: drag,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
          child: Center(
            child: Text("Everything's grabbed.", style: TextStyle(fontSize: 14, color: context.fmColors.textMuted)),
          ),
        ),
      );
    }
    return FmRowDisplacement(
      key: const ValueKey<String>('footer-spacer'),
      drag: drag,
      // Tall enough to clear the floating add-item dock (§2.5) pinned over
      // the bottom of this page's own body.
      child: const SizedBox(height: 96),
    );
  }

  Widget _itemRow(
    BuildContext context,
    ShoppingItem item,
    FmRowDrag drag,
    FmDensity density, {
    required Key key,
  }) {
    return Dismissible(
      key: key,
      background: _swipeBackground(alignEnd: false, color: context.fmColors.green, symbol: '✓'),
      secondaryBackground: _swipeBackground(alignEnd: true, color: context.fmColors.red, symbol: '✕'),
      confirmDismiss: (DismissDirection direction) async {
        if (direction == DismissDirection.startToEnd) {
          await _togglePurchased(item);
          return false; // Check-off: row stays, list re-groups on rebuild.
        }
        return true; // Delete: swipe left removes the row.
      },
      onDismissed: (_) => _deleteItem(item),
      child: FmListRow(
        title: item.name,
        qty: _qtyLabel(item),
        note: item.note,
        showCheckbox: true,
        checked: item.isPurchased,
        struck: item.isStruck,
        trailing: FmRowTrailing.grip,
        density: density,
        onToggle: (_) => _togglePurchased(item),
        onTitleTap: () => _handleNameSingleTap(item),
        onTitleDoubleTap: () => _handleNameDoubleTap(item),
        drag: drag,
        cardStyle: true,
      ),
    );
  }

  String? _qtyLabel(ShoppingItem item) {
    final String? quantity = item.quantity == null ? null : '${item.quantity!.toInt()}';
    if (quantity == null && item.unit == null) {
      return null;
    }
    return <String>[if (quantity != null) quantity, if (item.unit != null) item.unit!].join(' ');
  }

  Widget _swipeBackground({required bool alignEnd, required Color color, required String symbol}) {
    return Container(
      color: color,
      alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Text(symbol, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
    );
  }

  Widget _checkedSectionHeader(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => _checkedSectionExpanded = !_checkedSectionExpanded),
      child: Container(
        decoration: BoxDecoration(
          color: context.fmColors.canvas,
          border: Border(bottom: BorderSide(color: context.fmColors.borderSubtle, width: 1)),
        ),
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '($_checkedCount) ${_checkedSectionExpanded ? 'Hide' : 'Show'} checked items',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: context.fmColors.textSecondary),
              ),
              const SizedBox(width: 6),
              Text(_checkedSectionExpanded ? '˄' : '˅', style: TextStyle(color: context.fmColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }

  /// Checked/purchased items are rendered through the same [FmListRow] path
  /// as active items (spec 010 FR-010, clarification: the checked section
  /// is retired in favor of the shared component) — `checked: true` hides
  /// the grip and disables dragging regardless of `trailing`/`drag`, so
  /// this row simply passes `FmRowDrag.disabled` and `trailing: none`.
  Widget _checkedItemRow(BuildContext context, ShoppingItem item, FmDensity density, {required Key key}) {
    return Dismissible(
      key: key,
      direction: DismissDirection.endToStart,
      background: _swipeBackground(alignEnd: true, color: context.fmColors.red, symbol: '✕'),
      onDismissed: (_) => _deleteItem(item),
      child: FmListRow(
        title: item.name,
        qty: _qtyLabel(item),
        note: item.note,
        showCheckbox: true,
        checked: true,
        struck: true,
        trailing: FmRowTrailing.none,
        density: density,
        onToggle: (_) => _togglePurchased(item),
        drag: FmRowDrag.disabled,
        cardStyle: true,
      ),
    );
  }

  Widget _toastOrUndoBar(BuildContext context) {
    if (_pendingUndoItem != null) {
      final Color onAccent = context.fmColors.textOnAccent;
      return GestureDetector(
        onTap: _undoDelete,
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          color: context.fmColors.greenFill,
          child: Stack(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '"${_pendingUndoItem!.name}" removed',
                        style: TextStyle(color: onAccent, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Text(
                      'UNDO',
                      style: TextStyle(color: onAccent, fontWeight: FontWeight.bold, letterSpacing: 0.5),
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
                      Container(color: onAccent.withValues(alpha: 0.18)),
                      AnimatedBuilder(
                        animation: _undoCountdownController,
                        builder: (BuildContext context, Widget? _) {
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: (1 - _undoCountdownController.value).clamp(0, 1),
                              child: Container(color: onAccent),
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
        decoration:
            BoxDecoration(color: context.fmColors.surfaceCard, border: Border.all(color: context.fmColors.border)),
        child: Row(
          children: <Widget>[
            Text('✦', style: TextStyle(color: context.fmColors.green)),
            const SizedBox(width: 10),
            Expanded(child: Text(_toastMessage!, style: TextStyle(color: context.fmColors.textPrimary))),
            Text(
              'AI',
              style: TextStyle(fontFamily: monoFont, fontWeight: FontWeight.bold, color: context.fmColors.green),
            ),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }

  /// Spec 015 US3: the design-system `FmAddItemBar` (72dp bar, whole-number
  /// quantity stepper min-1/default-1, icon-only submit) replaces the
  /// former ad-hoc add row — see research.md §5/§6. `resizeToAvoidBottomInset`
  /// (Scaffold's default) already keeps this bar above the keyboard since
  /// it sits in the `Column`'s last slot inside `SafeArea`; nothing extra
  /// is needed here for keyboard anchoring (FR-011).
  Widget _addItemBar() {
    return FmAddItemBar(
      onSubmit: (String name, int quantity) => unawaited(_commitAddItem(name, quantity)),
    );
  }
}
