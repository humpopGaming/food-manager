import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../design/design.dart';
import '../models/categorisation_suggestion.dart';
import '../models/category.dart';
import '../models/category_correction.dart';
import '../models/shopping_amounts.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import 'shared_list_actions.dart';
import '../services/alexa_connection_service.dart' show DrawerAlexaState, drawerAlexaState, friendlyAlexaError;
import '../services/analytics_service.dart' show AnalyticsEntryPoint, SubmitMethod;
import '../services/app_services.dart';
import '../services/invite_link_service.dart' show inviteShareMessage;
import '../services/duplicate_item_exception.dart';
import '../services/entitlement_service.dart' show Feature;
import '../services/feature_tips_service.dart';
import '../services/guided_tour_service.dart';
import '../services/household_repository.dart';
import '../services/household_sync_service.dart' show SyncOutcome;
import '../services/invite_service.dart' show InviteResult;
import '../services/list_repository.dart';
import '../services/membership_service.dart';
import '../services/session_token_store.dart' show ConnectEntryPoint;
import '../services/settings_service.dart';
import '../services/shopping_list_repository.dart';
import 'feature_tip_slot.dart';
import 'alexa_connect_launcher.dart';
import 'category_management_page.dart';
import 'settings_page.dart';
import '../design/core/app_mark.dart';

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
  const ShoppingListPage({
    required this.services,
    required this.list,
    this.onDeleted,
    this.onLeft,
    this.onOpenSettings,
    super.key,
  });

  final AppServices services;
  final ShoppingList list;

  /// Invoked with the deleted list instead of `Navigator.pop`ping it, when
  /// this page is shown as tab content inside `RootShellPage` rather than
  /// pushed onto the app `Navigator` (there's no route to pop back to).
  /// When null, falls back to the original `Navigator.of(context).pop(list)`
  /// so pages/tests that still push this directly are unaffected.
  final ValueChanged<ShoppingList>? onDeleted;

  /// Told when this device is no longer on the list (it left, or was removed), when shown as tab
  /// content. When null, the pushed page pops itself.
  final VoidCallback? onLeft;

  /// Set by [RootShellPage] to switch to the Settings tab (keeping the
  /// bottom nav bar visible) instead of pushing [SettingsPage] onto the app
  /// `Navigator`, which would cover the shell full-screen, bar included.
  /// Null falls back to the original push-based behavior (standalone tests).
  final VoidCallback? onOpenSettings;

  @override
  State<ShoppingListPage> createState() => _ShoppingListPageState();
}

class _ShoppingListPageState extends State<ShoppingListPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final ShoppingListRepository _shoppingListRepository = widget.services.shoppingListRepositoryFor(widget.list);

  List<ShoppingItem> _allItems = <ShoppingItem>[];
  List<Category> _categories = <Category>[];
  bool _isLoading = true;
  // The add-item bar is usable before the first load finishes; adding waits
  // for it so categorisation isn't handed an empty category list.
  late final Future<void> _initialLoad;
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

  /// Polls the server for this list while it's on screen — the sole
  /// replacement for the old (never-actually-working, see
  /// `AppServices.syncListWithServer`) SignalR hub reconcile. A no-op tick
  /// for a local-only list (`_householdId == null`).
  Timer? _syncTimer;
  static const Duration _syncInterval = Duration(seconds: 30);

  Timer? _toastTimer;
  String? _toastMessage;

  /// The server no longer recognises this phone (401), so this list can't sync (spec 036).
  bool _rejected = false;

  // Premium smart item suggestions (#77): chips above the add field, from the on-device add
  // history. Empty for a free user, with suggestions switched off, or while the field is unfocused.
  List<String> _suggestions = <String>[];
  String _addQuery = '';
  bool _addFocused = false;
  int _suggestionLookup = 0;

  Timer? _undoTimer;
  ShoppingItem? _pendingUndoItem;
  late final AnimationController _undoCountdownController;

  // STITCH-HANDOVER.md §3.1: the List Options popover anchors below-right
  // of this "⋮" button rather than sliding up as a bottom sheet.
  final GlobalKey _listOptionsButtonKey = GlobalKey();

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
    widget.services.guidedTour.current.addListener(_onTourStep);
    // The tour opens this page during its Add items step, after that step was announced.
    if (widget.services.guidedTour.isRunning) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onTourStep());
    }
    WidgetsBinding.instance.addObserver(this);
    _initialLoad = _load();
    // A shared list's server sync is a nice-to-have on top of the
    // local-first CRUD flow above, not a hard dependency — offline/unreachable
    // shouldn't surface as an unhandled async exception.
    unawaited(_syncWithServer());
    _syncTimer = Timer.periodic(_syncInterval, (_) => unawaited(_syncWithServer()));
  }

  @override
  void dispose() {
    widget.services.guidedTour.current.removeListener(_onTourStep);
    _closeTourMenu();
    _toastTimer?.cancel();
    _undoTimer?.cancel();
    _undoCountdownController.dispose();
    _autoDeleteTimer?.cancel();
    _syncTimer?.cancel();
    widget.services.alexaConnectionService.status.removeListener(_onAlexaStatusChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncWithServer());
    }
  }

  /// Pulls the server's authoritative item list for this list and reloads
  /// from disk to pick it up. A no-op for a local-only list — `_load()` is
  /// deliberately not re-run in that case, matching the old hub-triggered
  /// reconcile's behaviour (it never fired for a local-only list either), so
  /// a sync tick can never race a concurrent local mutation (e.g. this list
  /// being deleted) with a redundant reload. Failures are swallowed — same
  /// "nice to have" posture as before; a network hiccup here must never
  /// surface to the user or block the page.
  Future<void> _syncWithServer() async {
    // Read from storage, not widget.list: the list may have been shared or
    // joined since this page was pushed with its snapshot.
    final String? householdId;
    try {
      householdId = (await widget.services.listRepository.getById(widget.list.id)).householdId;
    } catch (_) {
      return;
    }
    if (householdId == null) return;
    final SyncOutcome outcome;
    try {
      outcome = await widget.services.syncListWithServer(householdId, _shoppingListRepository);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    // A failed fetch (offline, server trouble) says nothing either way, so the banner stays as it was.
    if (outcome == SyncOutcome.ok || outcome == SyncOutcome.rejected) {
      setState(() => _rejected = outcome == SyncOutcome.rejected);
    }
    if (outcome == SyncOutcome.removed) {
      // This device is no longer a member (spec 016, FR-006) — leave
      // Navigator with nothing further to show for it.
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      widget.onLeft?.call();
      return;
    }
    await _load();
    if (!mounted) return;
    await widget.services.householdSyncService.categoriseVoiceItems(
      householdId,
      _shoppingListRepository,
      onCategorised: () async {
        if (mounted) await _load();
      },
    );
  }

  Future<void> _load() async {
    final List<Category> allCategories = await widget.services.categoryRepository.getAll();
    final List<ShoppingItem> items = await _shoppingListRepository.getAll();
    final AutoDeleteMinutes autoDelete = await widget.services.settingsService.getAutoDeleteMinutes();
    await widget.services.settingsService.getListItemSize();
    final String deviceId = (await widget.services.householdRepository.read()).deviceId;
    // Re-read this list's own categoryOrder from disk rather than trusting
    // `widget.list.categoryOrder` — a snapshot taken when this page was
    // pushed. Manage Categories persists a reorder to a freshly
    // deserialized copy of the list (ListRepository.setCategoryOrder), so
    // `widget.list` itself never sees that change in place; without this
    // re-fetch, returning from Manage Categories after a reorder left the
    // shopping list showing the stale order until a full app restart
    // (spec 015, US1).
    final ShoppingList freshList = await widget.services.listRepository.getById(widget.list.id);
    final List<String> categoryOrder = freshList.categoryOrder;
    final String? householdId = freshList.householdId ?? _householdId;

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

  Future<void> _connectToAlexa() {
    unawaited(widget.services.featureTips.markUsed(AppFeature.voice));
    return _launchAlexaConnect();
  }

  Future<void> _launchAlexaConnect() => launchAlexaConnectFlow(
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
    // Read fresh: what an undo restores must hold every Item added since the page opened, and be
    // the objects telemetry marks as recorded (spec 033).
    ShoppingList leaving = widget.list;
    try {
      leaving = await widget.services.listRepository.getById(widget.list.id);
    } on StateError {
      // Already gone (removed by a sync): the page's copy is all there is.
    }
    // Before the Delete is saved, and not waited for (spec 033).
    unawaited(widget.services.categorisationTelemetryService.itemsDiscarded(leaving.id, leaving.items));
    await widget.services.listRepository.delete(leaving.id);
    if (!mounted) {
      return;
    }
    if (widget.onDeleted != null) {
      widget.onDeleted!(leaving);
    } else {
      Navigator.of(context).pop(leaving);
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

    bool left = false;
    await showFmBottomSheet<void>(
      context,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          return FmCollaboratorsSheet(
            people: members
                .map((MembershipInfo m) =>
                    FmCollaboratorPerson(id: m.memberId, label: m.label, isOwner: m.isOwner, isYou: m.isYou, joinedAt: m.joinedAt))
                .toList(),
            viewerDeviceId: _deviceId,
            viewerIsOwner: _isOwner,
            listName: widget.list.name,
            onRemovePerson: (FmCollaboratorPerson person) async {
              if (await removeListMember(context, widget.services, householdId, person.id)) {
                members = members.where((MembershipInfo m) => m.memberId != person.id).toList();
                if (context.mounted) setSheetState(() {});
                // The household itself may have gone, taking everyone else with it (#152).
                final Set<String> remaining = await widget.services.membershipService.memberIds(householdId);
                members = members.where((MembershipInfo m) => remaining.contains(m.memberId)).toList();
                if (context.mounted) setSheetState(() {});
              }
            },
            onLeave: (FmCollaboratorPerson person) async {
              left = await leaveSharedList(context, widget.services, householdId, widget.list.name);
              if (left && context.mounted) {
                Navigator.of(context).maybePop();
              }
            },
          );
        },
      ),
    );
    if (left) {
      _closeAfterLeaving();
      return;
    }
    unawaited(_refreshMemberCount(householdId));
  }

  Future<void> _reconnect() async {
    final bool confirmed = await showFmConfirmDialog(
      context,
      title: 'Reconnect this phone?',
      body: 'Every shared list on this phone stops being shared. No Items are deleted. For a list someone '
          'shared with you, ask them for a new invite. For a list you own, share it again and send new invites.',
      confirmLabel: 'Reconnect',
    );
    if (!confirmed || !mounted) return;
    await widget.services.reconnectWithNewIdentity();
    _closeAfterLeaving();
  }

  Widget _rejectedBanner(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Container(
      key: const Key('shopping-list-rejected-banner'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.red),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              "This phone is no longer recognised, so this list isn't syncing.",
              style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 13, color: colors.textPrimary),
            ),
          ),
          TextButton(
            key: const Key('shopping-list-rejected-reconnect'),
            onPressed: () => unawaited(_reconnect()),
            child: const Text('Reconnect'),
          ),
        ],
      ),
    );
  }

  Future<void> _leaveList() async {
    final String? householdId = _listHouseholdId;
    if (householdId == null || !await showFmLeaveListDialog(context, listName: widget.list.name) || !mounted) return;
    if (await leaveSharedList(context, widget.services, householdId, widget.list.name)) _closeAfterLeaving();
  }

  void _closeAfterLeaving() {
    if (!mounted) return;
    if (widget.onLeft != null) {
      widget.onLeft!();
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Opens the Share Shopping List sheet (STITCH-HANDOVER.md §6) — owner
  /// only, generates a fresh invite and previews current collaborators via
  /// [_loadShareCollaborators]. `share_plus`/clipboard side effects (the
  /// actual "Text"/"WhatsApp"/"Copy" behavior) live here, not on the
  /// design-system widget, matching `FmCollaboratorsSheet`'s own
  /// caller-owns-persistence/side-effects split.
  Future<void> _openShareList() async {
    unawaited(widget.services.featureTips.markUsed(AppFeature.shareList));
    await showFmShareListSheet(
      context,
      listName: widget.list.name,
      viewerDeviceId: _deviceId,
      onRemovePerson: (FmCollaboratorPerson person) async {
        // Read from storage: the first invite of this sheet may only just have shared the list.
        final String? householdId = (await widget.services.listRepository.getById(widget.list.id)).householdId;
        if (householdId == null || !mounted) return false;
        final bool removed = await removeListMember(context, widget.services, householdId, person.id);
        if (removed) unawaited(_refreshMemberCount(householdId));
        return removed;
      },
      generateInvite: (String recipientName) async {
        try {
          final InviteResult result = await widget.services.inviteService.generateInvite(widget.list.id, recipientName);
          return FmShareInviteResult(code: result.inviteCode, expiresAt: result.expiresAt);
        } catch (error, stack) {
          // The sheet shows its own retry message; this keeps the cause.
          widget.services.errorReportingService.report(error, stack, 'share.generate_invite');
          rethrow;
        }
      },
      loadCollaborators: _loadShareCollaborators,
      onShareText: (String code) => unawaited(_shareInviteCode(code)),
      onShareWhatsApp: (String code) => unawaited(_shareInviteCode(code)),
      onCopyCode: (String code) => unawaited(Clipboard.setData(ClipboardData(text: code))),
      isOffline: widget.services.connectivityService.isOffline,
    );
  }

  /// `share_plus` opens the OS share sheet with whatever apps (Messages,
  /// WhatsApp, etc.) the user has installed — same as the retired page's
  /// own `_shareVia`, there's no way to target a specific app directly, so
  /// both the "Text / SMS" and "WhatsApp" quick-share buttons funnel here.
  Future<void> _shareInviteCode(String code) async {
    unawaited(SharePlus.instance.share(
      ShareParams(text: inviteShareMessage(code)),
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
            FmCollaboratorPerson(id: m.memberId, label: m.label, isOwner: m.isOwner, isYou: m.isYou, joinedAt: m.joinedAt))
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
    unawaited(widget.services.categorisationTelemetryService.itemsDiscarded(widget.list.id, toRemove));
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

  /// An Item in a Category this phone doesn't have (another member's own Category, or one deleted
  /// here) is shown as Uncategorised rather than not at all.
  String _shownCategoryId(ShoppingItem item) =>
      _categories.any((Category c) => c.id == item.categoryId) ? item.categoryId : kUncategorizedId;

  List<MapEntry<Category, List<ShoppingItem>>> _groupedItems() {
    final List<MapEntry<Category, List<ShoppingItem>>> result = <MapEntry<Category, List<ShoppingItem>>>[];
    for (final Category category in _categories) {
      if (!_categoryFilter.isAll && _categoryFilter.categoryId != category.id) {
        continue;
      }
      final List<ShoppingItem> items =
          _allItems.where((ShoppingItem i) => !i.isPurchased && _shownCategoryId(i) == category.id).toList();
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
        final String id = _shownCategoryId(item);
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    return counts;
  }

  void _onAddQueryChanged(String text, {required bool focused}) {
    _addQuery = text;
    _addFocused = focused;
    unawaited(_refreshSuggestions());
  }

  /// Looks up the chips for the current add-field text. Fully on-device, so there is no connection
  /// to wait for; if anything goes wrong the add bar simply shows no chips. A newer lookup
  /// supersedes an older one still in flight.
  Future<void> _refreshSuggestions() async {
    final int lookup = ++_suggestionLookup;
    List<String> next = const <String>[];
    try {
      final SettingsService settings = widget.services.settingsService;
      if (_addFocused &&
          widget.services.entitlementService.has(Feature.listPrediction) &&
          await settings.getSuggestionsEnabled()) {
        next = await widget.services.purchaseHistoryService.suggest(
          prefix: _addQuery,
          exclude: _allItems.map((ShoppingItem i) => i.name).toSet(),
          limit: await settings.getSuggestionCount(),
        );
      }
    } catch (error, stack) {
      widget.services.errorReportingService.report(error, stack, 'shopping_list.suggest');
    }
    if (!mounted || lookup != _suggestionLookup) {
      return;
    }
    if (next.length != _suggestions.length || !_sameNames(next, _suggestions)) {
      setState(() => _suggestions = next);
    }
  }

  static bool _sameNames(List<String> a, List<String> b) {
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  /// Every add counts towards the history, however it was entered — unless the user has switched
  /// suggestions off, in which case nothing more is remembered.
  Future<void> _recordPurchaseHistory(String name) async {
    try {
      if (await widget.services.settingsService.getSuggestionsEnabled()) {
        await widget.services.purchaseHistoryService.record(name);
      }
    } catch (error, stack) {
      widget.services.errorReportingService.report(error, stack, 'shopping_list.record_history');
    }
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
  Future<void> _commitAddItem(String rawName, int rawQuantity, {required SubmitMethod submitMethod}) async {
    final String raw = rawName.trim();
    if (raw.isEmpty) {
      return;
    }
    final int quantity = rawQuantity < 1 ? 1 : rawQuantity;
    await _initialLoad;
    if (!mounted) {
      return;
    }
    final CategorisationResult suggestion =
        await widget.services.aiCategorizationService.suggestWithDetails(raw, _categories);
    final String categoryId = suggestion.categoryId;

    try {
      final DateTime addedAt = DateTime.now().toUtc();
      final ShoppingItem added = await _shoppingListRepository.add(
        ShoppingItem(
          id: '',
          name: raw,
          categoryId: categoryId,
          quantity: quantity.toDouble(),
          createdAt: addedAt,
          updatedAt: addedAt,
        ),
      );
      unawaited(_recordPurchaseHistory(added.name));
      unawaited(widget.services.onboardingMilestoneTracker.recordItemAdded());
      unawaited(widget.services.analyticsService.itemAdded(submitMethod, quantity != 1));
      unawaited(widget.services.categorisationTelemetryService.itemAdded(widget.list.id, added, suggestion));
      if (!mounted) {
        return;
      }
      setState(() => _allItems.add(added));
      unawaited(_refreshSuggestions());
      final String categoryName =
          _categories.firstWhere((Category c) => c.id == categoryId, orElse: () => _categories.first).name;
      _showToast('Sorted into $categoryName');
    } on DuplicateItemException catch (e) {
      _showToast('"${e.itemName}" is already on your list');
    }
  }

  // ── The guided tour, on this real screen ────────────────────────────────────

  /// The example item the tour added (deleted again when the tour ends), and how to close the
  /// options menu the tour opened.
  String? _tourItemId;
  Future<void>? _tourItemAdding;
  Completer<void>? _tourMenuClose;

  void _closeTourMenu() {
    final Completer<void>? close = _tourMenuClose;
    if (close != null && !close.isCompleted) close.complete();
    _tourMenuClose = null;
  }

  ShoppingItem? get _tourItem {
    for (final ShoppingItem i in _allItems) {
      if (i.id == _tourItemId) return i;
    }
    return null;
  }

  /// Each tour step that belongs to an open list does its thing here: add the example item, open
  /// its edit sheet, open the options menu, open Manage Categories. Whatever the previous step
  /// opened as a route the shell has already closed; the options menu is closed here.
  void _onTourStep() {
    final TourTarget? target = widget.services.guidedTour.current.value?.target;
    // The menu shows across its two steps (the menu, then its Manage Categories row) and closes
    // for any other.
    final bool menuStep = target == TourTarget.optionsMenu || target == TourTarget.categoriesRow;
    if (!menuStep) {
      _closeTourMenu();
    }
    if (!mounted) return;
    setState(() {}); // the example row carries the spotlight key only during its step
    if (menuStep && _tourMenuClose == null) {
      unawaited(_openListOptions(forTour: true));
      return;
    }
    switch (target) {
      case TourTarget.addItem:
        unawaited(_warmTourCategorisation());
      case TourTarget.newItem:
        unawaited(_tourItemAdding = _addTourItem());
      case TourTarget.editSheet:
        unawaited(_openTourEditSheet());
      case TourTarget.categories:
        unawaited(_openManageCategories());
      default:
        break;
    }
  }

  /// The first categorisation on a fresh install loads the model, which takes seconds; doing it
  /// while the Add items step shows makes the example item appear at once on Next.
  Future<void> _warmTourCategorisation() async {
    try {
      await _initialLoad;
      if (!mounted) return;
      final String name = tourSteps.firstWhere((TourStep s) => s.target == TourTarget.addItem).demoText ?? 'Test item';
      await widget.services.aiCategorizationService.suggestWithDetails(name, _categories);
    } catch (error, stack) {
      widget.services.errorReportingService.report(error, stack, 'tour.warm_categorisation');
    }
  }

  /// Opens the example item's real edit sheet, waiting for the item if Next was pressed before it
  /// finished saving.
  Future<void> _openTourEditSheet() async {
    await _tourItemAdding;
    final ShoppingItem? item = _tourItem;
    if (!mounted || item == null || widget.services.guidedTour.current.value?.target != TourTarget.editSheet) return;
    await _handleNameHold(item, forTour: true);
  }

  /// Adds the tour's example item for real, sorted like any other, without counting it as the
  /// user's (no analytics, milestones or purchase history). Never on a shared list, where the
  /// household would see it. Deleted again when the tour ends.
  Future<void> _addTourItem() async {
    if (_tourItemId != null || widget.list.householdId != null) return;
    await _initialLoad;
    if (!mounted) return;
    final String name = tourSteps.firstWhere((TourStep s) => s.target == TourTarget.addItem).demoText ?? 'Test item';
    final String categoryId =
        (await widget.services.aiCategorizationService.suggestWithDetails(name, _categories)).categoryId;
    final ShoppingListRepository repository = _shoppingListRepository;
    final ShoppingItem added;
    try {
      final DateTime now = DateTime.now().toUtc();
      added = await repository
          .add(ShoppingItem(id: '', name: name, categoryId: categoryId, createdAt: now, updatedAt: now));
    } on DuplicateItemException {
      return; // The user already has one; the step shows its card without a spotlight.
    }
    Future<void> remove() async {
      await repository.delete(added.id);
      if (mounted) setState(() => _allItems.removeWhere((ShoppingItem i) => i.id == added.id));
      if (_tourItemId == added.id) _tourItemId = null;
    }

    if (!widget.services.guidedTour.isRunning) {
      await remove(); // skipped while it was being added
      return;
    }
    widget.services.guidedTour.onEnd(remove);
    if (!mounted) return;
    setState(() {
      _tourItemId = added.id;
      _allItems.add(added);
    });
    final String categoryName =
        _categories.firstWhere((Category c) => c.id == categoryId, orElse: () => _categories.first).name;
    _showToast('Sorted into $categoryName');
  }

  Future<void> _togglePurchased(ShoppingItem item) async {
    setState(() {
      item.isPurchased = !item.isPurchased;
      item.checkedAt = item.isPurchased ? DateTime.now().toUtc() : null;
    });
    await _shoppingListRepository.update(item);
  }

  Future<void> _toggleStruck(ShoppingItem item) async {
    unawaited(widget.services.featureTips.markUsed(AppFeature.strikeThrough));
    setState(() => item.isStruck = !item.isStruck);
    if (item.isStruck) {
      unawaited(widget.services.categorisationTelemetryService.itemStruck(widget.list.id, item));
    }
    await _shoppingListRepository.update(item);
  }

  // A tap strikes through at once: there is no double-tap any more (it made every tap wait for a
  // possible second one). Editing is press-and-hold, `_handleNameHold` below.
  void _handleNameSingleTap(ShoppingItem item) {
    // Same light tier as the checkbox — a peer state change, not a
    // heavier or lighter class of action (MOTION-HAPTICS-SOUND-AUDIT.md
    // §1).
    HapticFeedback.selectionClick();
    unawaited(_toggleStruck(item));
  }

  Future<void> _handleNameHold(ShoppingItem item, {bool forTour = false}) async {
    if (!forTour) unawaited(widget.services.featureTips.markUsed(AppFeature.editItem));
    final String originalCategoryId = item.categoryId;
    await showFmEditItemSheet(
      context,
      listName: widget.list.name,
      name: item.name,
      categoryId: item.categoryId,
      categories: _categories
          .map(
              (Category c) => FmEditItemCategoryOption(id: c.id, name: c.name, icon: c.icon ?? categoryIconFor(c.name)))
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
          unawaited(widget.services.categorisationTelemetryService.itemMoved(widget.list.id, item,
              fromCategoryId: originalCategoryId, toCategoryId: result.categoryId));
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
      sheetKey: forTour ? widget.services.guidedTour.keyFor(TourTarget.editSheet) : null,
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
    unawaited(widget.services.featureTips.markUsed(AppFeature.deleteItem));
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
    // Before the Delete is saved: the service reads the Item's stored suggestion.
    unawaited(widget.services.categorisationTelemetryService.itemDiscarded(widget.list.id, item));
    await _shoppingListRepository.delete(item.id);
  }

  Future<void> _undoDelete() async {
    final ShoppingItem? item = _pendingUndoItem;
    _clearPendingUndo();
    if (item == null) {
      return;
    }
    try {
      final ShoppingItem restored = await _shoppingListRepository.add(item);
      if (!mounted) {
        return;
      }
      setState(() => _allItems.add(restored));
    } on DuplicateItemException catch (e) {
      // The same name came back in the meantime (typed again, or synced onto a shared list).
      if (mounted) _showToast('"${e.itemName}" is already on your list');
    }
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
      _applyReorder(dragged, categoryId: _shownCategoryId(above.item), afterItemId: above.item.id);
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
          targetCategory = _categories.firstWhere((Category c) => c.id == _shownCategoryId(row.item));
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
    // Moving within the section an Item is shown in is not a change of Category.
    if (categoryId == _shownCategoryId(dragged)) {
      categoryId = originalCategoryId;
    }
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
      unawaited(widget.services.categorisationTelemetryService
          .itemMoved(widget.list.id, dragged, fromCategoryId: originalCategoryId, toCategoryId: categoryId));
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
  Future<void> _openListOptions({bool forTour = false}) async {
    if (forTour) _tourMenuClose = Completer<void>();
    final int activeCount = _allItems.where((ShoppingItem i) => !i.isPurchased).length;
    final FmListOptionRow? alexaRow = _alexaOptionRow();
    await showFmListOptionsSheet(
      context,
      anchorKey: _listOptionsButtonKey,
      itemCount: activeCount,
      rows: <FmListOptionRow>[
        FmListOptionRow(
          key: forTour ? widget.services.guidedTour.keyFor(TourTarget.categoriesRow) : null,
          icon: Icons.category_outlined,
          title: 'Manage Categories',
          description: 'Organize & custom aisles',
          onTap: () {
            unawaited(widget.services.featureTips.markUsed(AppFeature.manageCategories));
            unawaited(_openManageCategories());
          },
        ),
        if (_isOwner)
          FmListOptionRow(
            icon: Icons.ios_share,
            title: _listHouseholdId == null ? 'Share List' : 'Share and manage people',
            description: _listHouseholdId == null ? 'Invite with a 5-digit code' : 'Invite or remove',
            onTap: () => unawaited(_openShareList()),
          )
        else if (_listHouseholdId != null)
          FmListOptionRow(
            icon: Icons.people_outline,
            title: 'Shared With',
            description: 'See who is on this list',
            onTap: () => unawaited(_openCollaborators()),
          ),
        if (alexaRow != null) alexaRow,
        FmListOptionRow(
          icon: Icons.settings_outlined,
          title: 'Settings',
          description: 'Row density & preferences',
          tint: FmListOptionTint.tertiary,
          onTap: () {
            if (widget.onOpenSettings != null) {
              widget.onOpenSettings!();
              return;
            }
            Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                  settings: const RouteSettings(name: '/settings'),
                  builder: (_) => SettingsPage(services: widget.services)),
            );
          },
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
          : _listHouseholdId == null
              ? null
              : FmListOptionRow(
                  icon: Icons.logout,
                  title: 'Leave List',
                  description: 'Remove it from this phone',
                  destructive: true,
                  onTap: () => unawaited(_leaveList()),
                ),
      cardKey: forTour ? widget.services.guidedTour.keyFor(TourTarget.optionsMenu) : null,
      dismissWhen: forTour ? _tourMenuClose?.future : null,
    );
  }

  Future<void> _openManageCategories() => Navigator.of(context)
      .push<void>(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/shopping-list/manage-categories'),
          builder: (_) => CategoryManagementPage(services: widget.services, list: widget.list),
        ),
      )
      // The pushed page may have reordered (or renamed/added/deleted) categories — reload so this
      // page reflects it the instant it regains focus, not just on next launch.
      .then((_) => unawaited(_load()));

  @override
  Widget build(BuildContext context) {
    // App redesign round 2 (Stitch, spec 014): this screen renders via the
    // design system regardless of the app's own ambient theme — see
    // tasks.md "Round 2" for why this is scoped to a local `Theme` wrapper
    // rather than a global flip. Every color below reads `context.fmColors`
    // (resolved against this wrapper's `FmAppTheme.of(...)`, light or dark
    // per the device/Settings preference — dark-mode follow-up,
    // 2026-09-18), not the raw `AppColors.*` constants the not-yet-migrated
    // Alexa flow uses.
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) => Scaffold(
          backgroundColor: context.fmColors.canvas,
          appBar: AppBar(
            // Matches `RootShellPage`'s bottom `NavigationBar` fill exactly
            // (`root_shell_page.dart`: `surfaceContainerLowest` at 95%
            // alpha) — this previously used `canvas` instead, a visibly
            // different (and, pre-fix, differently-toned) color from the
            // bottom bar the user is otherwise happy with (found
            // 2026-09-17 design QA).
            backgroundColor: context.fmColors.surfaceContainerLowest.withValues(alpha: 0.95),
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
          // Tap-outside-to-dismiss (spec 018): nothing in this page previously moved focus
          // away from the add-item name field on an outside tap — Flutter doesn't do that
          // automatically, a `TextField` only loses focus when something explicitly calls
          // `unfocus()`. Without this, `add_abandoned` (below, via `FmAddItemBar.onAbandon`)
          // could never fire from an ordinary "typed something, tapped away" gesture — found
          // on a real device 2026-09-22, where tapping elsewhere left the cursor still in the
          // field even after the software keyboard was manually collapsed. `HitTestBehavior
          // .opaque` + `onTap` is the standard Flutter pattern: an inner widget (the add bar's
          // own `TextField`) still wins the gesture arena for taps that land on it, so tapping
          // into the field to type is unaffected — only a tap that lands on the empty list
          // area reaches this and unfocuses.
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => FocusScope.of(context).unfocus(),
            child: SafeArea(
              child: Stack(
                children: <Widget>[
                  Column(
                    children: <Widget>[
                      _progressBar(context),
                      if (_rejected) _rejectedBanner(context),
                      if (!_isLoading)
                        FeatureTipSlot(
                          services: widget.services,
                          screen: TipScreen.list,
                          hasItems: !_isListEmpty,
                          skip: _drawerAlexaState == DrawerAlexaState.notConnected
                              ? const <AppFeature>{}
                              : const <AppFeature>{AppFeature.voice},
                        ),
                      if (!_isLoading && !_isListEmpty) _categoryFilterChips(),
                      Expanded(
                        child: RefreshIndicator(
                          color: context.fmColors.green,
                          onRefresh: _syncWithServer,
                          child: _body(),
                        ),
                      ),
                    ],
                  ),
                  // STITCH-HANDOVER.md §2.5: a floating dock hovering above
                  // the page's own bottom edge, not a bar in the Column's own
                  // flow — see `FmAddItemBar`'s header. The undo/AI toast
                  // used to sit in the Column above, in the exact same
                  // bottom-of-screen region this Positioned dock occupies —
                  // since a Stack paints later children on top, the dock
                  // rendered OVER the toast, hiding its "UNDO" button behind
                  // an unresponsive add-item bar (found 2026-09-18). Both now
                  // share this one Positioned group, toast stacked directly
                  // above the dock in a plain Column, so there's no overlap
                  // regardless of either one's exact height.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _toastOrUndoBar(context),
                        KeyedSubtree(
                          key: widget.services.guidedTour.keyFor(TourTarget.addItem),
                          // The guided tour types its example into the field during its step.
                          child: ValueListenableBuilder<String>(
                            valueListenable: widget.services.guidedTour.typed,
                            builder: (BuildContext context, String typed, Widget? _) => _addItemBar(
                              demoText:
                                  widget.services.guidedTour.current.value?.target == TourTarget.addItem ? typed : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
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
  /// The title shows the active list's own name (`widget.list.name`) so a
  /// user with more than one list can tell which one is open — this page no
  /// longer has a back arrow (see `automaticallyImplyLeading: false` above);
  /// the "My Lists" bottom-nav tab is how a user returns to Lists Home
  /// instead. The logo is `FmAppMark` (the launcher icon), shared with every
  /// branded header.
  ///
  /// Previously this was the literal static string "My Lists" (a nav-model
  /// decision from 2026-09-15, STITCH-HANDOVER.md §2.1, matching Stitch
  /// exactly) — that made sense when this page only ever showed one implicit
  /// list, but multi-list support (list badges, letter colours) made it
  /// stale: every list showed the same generic title. Fixed as bug #55.
  Widget _brandedTitle(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const FmAppMark(),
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
                widget.list.name,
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
    // the brand green — `<section class="px-margin-mobile pt-2 pb-1">`
    // wrapping `<div class="w-full h-1.5 ... rounded-full ...">`: 16px
    // side margin, a 6px-tall (`h-1.5`) fully-rounded track, with 8px above
    // and 4px below before the filter chips. This previously had none of
    // that (full-bleed, square, 3px, no spacing) — found 2026-09-17 design
    // QA.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          height: 6,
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
        ),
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
      // A single, one-time gentle fade/rise-in — the empty state is the
      // one place DESIGN.md's Motion section allows a moment of
      // personality (MOTION-HAPTICS-SOUND-AUDIT.md §6). Skips straight to
      // the settled state under the OS reduce-motion setting; it must
      // never loop or replay while the empty state sits static on screen,
      // so this animates once per fresh appearance of this branch, not on
      // every rebuild (Flutter's implicit-animation semantics: the same
      // begin/end tween on an already-mounted TweenAnimationBuilder is a
      // no-op, it only plays on first mount).
      final bool reduceMotion = MediaQuery.of(context).disableAnimations;
      return TweenAnimationBuilder<double>(
        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 400),
        curve: Curves.easeOut,
        tween: Tween<double>(begin: reduceMotion ? 1 : 0, end: 1),
        builder: (BuildContext context, double t, Widget? child) => Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, (1 - t) * 12), child: child),
        ),
        // Staples go through the same path as typing into the add bar, so
        // categorisation, duplicate handling and the toast all behave alike.
        child: FmShoppingEmptyState(
          onAddStaple: (String name) => unawaited(_commitAddItem(name, 1, submitMethod: SubmitMethod.button)),
          // The same clearance the populated list leaves for the floating add-item dock.
          bottomInset: 96,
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
      // Lighter bookend to the pickup tick above (MOTION-HAPTICS-SOUND-
      // AUDIT.md §1).
      onDragEnded: (_) => HapticFeedback.selectionClick(),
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
            child: Text('All checked items are auto deleted',
                style: TextStyle(fontSize: 12, color: context.fmColors.textFaint)),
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
      background: _swipeBackground(
        alignEnd: false,
        color: context.fmColors.green,
        icon: Icons.check,
        label: 'Checked',
      ),
      secondaryBackground: _swipeBackground(
        alignEnd: true,
        color: context.fmColors.red,
        icon: Icons.delete,
        label: 'Deleted',
      ),
      confirmDismiss: (DismissDirection direction) async {
        if (direction == DismissDirection.startToEnd) {
          // Same light tier as a direct checkbox tap — swiping to check
          // off is the same class of action (MOTION-HAPTICS-SOUND-
          // AUDIT.md §1).
          HapticFeedback.selectionClick();
          await _togglePurchased(item);
          return false; // Check-off: row stays, list re-groups on rebuild.
        }
        // Firmer, distinct tap right at the commit threshold — swipe-to-
        // delete is destructive-feeling even with Undo available
        // (MOTION-HAPTICS-SOUND-AUDIT.md §1). `confirmDismiss` only fires
        // once, on release past the threshold, so this never fires per
        // pixel of swipe.
        HapticFeedback.mediumImpact();
        return true; // Delete: swipe left removes the row.
      },
      onDismissed: (_) => _deleteItem(item),
      child: _tourMark(
        item,
        FmListRow(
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
          onTitleHold: () => _handleNameHold(item),
          drag: drag,
          cardStyle: true,
        ),
      ),
    );
  }

  /// The tour's example item carries the spotlight key during its step only.
  Widget _tourMark(ShoppingItem item, Widget row) =>
      item.id == _tourItemId && widget.services.guidedTour.current.value?.target == TourTarget.newItem
          ? KeyedSubtree(key: widget.services.guidedTour.keyFor(TourTarget.newItem), child: row)
          : row;

  // Real Stitch markup (`shopping-list.html`): the chip always reads
  // "Qty {n}" (e.g. "Qty 1", "Qty 3"), never a bare number — this
  // previously rendered just the number (plus unit, if any), which read
  // as an unlabeled stray digit next to the item name (found 2026-09-17
  // design QA).
  String? _qtyLabel(ShoppingItem item) {
    // Whole numbers read "3"; an amount from a recipe can be fractional ("1.5 kg").
    final String? quantity = item.quantity == null ? null : ListAmount(item.quantity!).label;
    if (quantity == null && item.unit == null) {
      return null;
    }
    return <String>[if (quantity != null) 'Qty $quantity', if (item.unit != null) item.unit!].join(' ');
  }

  // STITCH-HANDOVER.md "Shopping List - Swipe to Delete & Undo Toast": the
  // real markup wraps the row and its reveal in one `rounded-xl
  // overflow-hidden` container — a solid brand-color fill, an uppercase
  // label, and a circular white/20%-fill icon badge, right-aligned for
  // delete (`justify-end`). The check-off direction has no Stitch source
  // (that screen only demonstrates delete) — mirrored here with the same
  // shape/wording pattern, left-aligned to match the swipe-right gesture
  // that reveals it, using the app's existing green/red swipe-direction
  // colors rather than inventing new ones.
  Widget _swipeBackground({
    required bool alignEnd,
    required Color color,
    required IconData icon,
    required String label,
  }) {
    final List<Widget> content = <Widget>[
      Text(
        label.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.8,
        ),
      ),
      const SizedBox(width: 8),
      Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.2),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: Colors.white),
      ),
    ];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(FmRadius.card)),
      alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: alignEnd ? content : content.reversed.toList(),
      ),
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
      background: _swipeBackground(
        alignEnd: true,
        color: context.fmColors.red,
        icon: Icons.delete,
        label: 'Deleted',
      ),
      confirmDismiss: (_) async {
        // Same "point of no return" tap as the active-row delete swipe
        // above (MOTION-HAPTICS-SOUND-AUDIT.md §1) — only fires once, on
        // release past the threshold.
        HapticFeedback.mediumImpact();
        return true;
      },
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

  // STITCH-HANDOVER.md "Shopping List - Swipe to Delete & Undo Toast": the
  // real markup is a dark floating "toast" card (`bg-[#16221a]`, not the
  // app's usual light surfaces) — a `delete`-icon badge, "<name>" removed
  // text, a light-green `primary-fixed` UNDO pill, and a thin depleting
  // progress bar along the bottom edge. Unlike most of this app's Stitch
  // restyles, this element intentionally stays dark regardless of theme —
  // the same non-token-shared treatment the Delete List confirmation dialog
  // already established (STITCH-HANDOVER.md §4) for a Stitch screen with its
  // own standalone palette; `#ffb4ab` (the icon glyph color) is ported
  // as the literal hex Stitch specifies, matching Material's own dark-theme
  // error color rather than inventing a token for a single call site.
  Widget _toastOrUndoBar(BuildContext context) {
    if (_pendingUndoItem != null) {
      const Color cardBg = Color(0xFF16221A);
      const Color errorGlyph = Color(0xFFFFB4AB);
      final Color undoBg = context.fmColors.primaryFixed;
      final Color undoText = context.fmColors.onPrimaryFixed;
      final Color trackColor = Colors.white.withValues(alpha: 0.1);
      final Color fillColor = context.fmColors.secondaryFixed;
      return GestureDetector(
        onTap: _undoDelete,
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(FmRadius.card),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x47000000), blurRadius: 30, offset: Offset(0, 8)),
            ],
          ),
          child: Stack(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: context.fmColors.errorContainer.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.delete, size: 17, color: errorGlyph),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: RichText(
                        overflow: TextOverflow.ellipsis,
                        text: TextSpan(
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
                          children: <InlineSpan>[
                            TextSpan(
                              text: '"${_pendingUndoItem!.name}"',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const TextSpan(text: ' removed'),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Semantics(
                      button: true,
                      label: 'Undo delete',
                      excludeSemantics: true,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: undoBg, borderRadius: BorderRadius.circular(8)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(Icons.undo, size: 16, color: undoText),
                            const SizedBox(width: 4),
                            Text(
                              'UNDO',
                              style: TextStyle(color: undoText, fontWeight: FontWeight.w600, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SizedBox(
                  height: 2,
                  child: Stack(
                    children: <Widget>[
                      Container(color: trackColor),
                      AnimatedBuilder(
                        animation: _undoCountdownController,
                        builder: (BuildContext context, Widget? _) {
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: (1 - _undoCountdownController.value).clamp(0, 1),
                              child: Container(color: fillColor),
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
              style: TextStyle(
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                  fontWeight: FontWeight.bold,
                  color: context.fmColors.green),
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
  Widget _addItemBar({String? demoText}) {
    return FmAddItemBar(
      demoText: demoText,
      suggestions: _suggestions,
      onQueryChanged: _onAddQueryChanged,
      onSubmit: (String name, int quantity, {required bool viaKeyboard}) => unawaited(_commitAddItem(
        name,
        quantity,
        submitMethod: viaKeyboard ? SubmitMethod.keyboard : SubmitMethod.button,
      )),
      onAbandon: () => unawaited(widget.services.analyticsService.addAbandoned()),
    );
  }
}
