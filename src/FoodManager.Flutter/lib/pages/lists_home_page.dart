import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../models/shopping_list.dart';
import '../services/alexa_connection_service.dart'
    show AlexaConnectionService, DrawerAlexaState, drawerAlexaState, friendlyAlexaError;
import '../services/analytics_service.dart' show AnalyticsEntryPoint;
import '../services/app_services.dart';
import '../services/household_repository.dart' show VoiceLinkStatus;
import '../services/list_repository.dart' show DuplicateListMode;
import '../services/membership_service.dart';
import '../services/session_token_store.dart' show ConnectEntryPoint;
import '../theme.dart';
import 'alexa_connect_launcher.dart';
import 'list_actions_sheet.dart';
import 'settings_page.dart';
import 'shopping_list_page.dart';

/// Top-level entry point (FR-014): create, switch between, and reorder
/// Shopping Lists. Single-tap opens a list (FR-003); press-and-hold-then-drag
/// reorders lists (FR-015); a bounded swipe "tease" always reverts and never
/// deletes/completes anything (Acceptance Scenario 6). Replaces the old
/// fixed 3-tab bottom navigation.
class ListsHomePage extends StatefulWidget {
  const ListsHomePage({required this.services, this.onOpenList, super.key});

  final AppServices services;

  /// When provided (by `RootShellPage`, so the bottom nav bar stays visible
  /// while a list is open — STITCH-HANDOVER.md's nav-model decision,
  /// 2026-09-15), opening a list calls this instead of pushing
  /// `ShoppingListPage` onto the app `Navigator`. Null falls back to the
  /// original push-based behavior (e.g. `lists_home_page_navigate_test.dart`
  /// pumps this page standalone, with no shell above it to supply one).
  final ValueChanged<ShoppingList>? onOpenList;

  @override
  State<ListsHomePage> createState() => ListsHomePageState();
}

class ListsHomePageState extends State<ListsHomePage> {
  final TextEditingController _addController = TextEditingController();

  List<ShoppingList> _lists = <ShoppingList>[];
  bool _isLoading = true;
  String _deviceId = '';
  String? _draggingListId;

  /// householdId → member count, populated in the background after `_load()`
  /// (spec 016, FR-008) — gates whether an owned, shared list's row shows
  /// the tappable collaborators badge (only once someone else has actually
  /// joined, not merely because an invite could be generated).
  final Map<String, int> _memberCounts = <String, int>{};

  Timer? _undoTimer;
  ShoppingList? _pendingUndoList;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _addController.dispose();
    _undoTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final String deviceId = (await widget.services.householdRepository.read()).deviceId;
    final List<ShoppingList> lists = await widget.services.listRepository.getAllOrdered();
    if (!mounted) {
      return;
    }
    setState(() {
      _lists = lists;
      _deviceId = deviceId;
      _isLoading = false;
    });
    unawaited(_refreshMemberCounts(lists));
  }

  /// Background refresh, one list at a time — never blocks the initial
  /// render, and renders from `MembershipService`'s own offline cache when
  /// there's no connection (FR-011).
  Future<void> _refreshMemberCounts(List<ShoppingList> lists) async {
    for (final ShoppingList list in lists) {
      final String? householdId = list.householdId;
      if (householdId == null) continue;
      final List<MembershipInfo> members = await widget.services.membershipService.getMembers(householdId);
      if (!mounted) return;
      setState(() => _memberCounts[householdId] = members.length);
    }
  }

  /// FR-008: the collaborators badge only appears once the list actually has
  /// someone besides its owner on it — not merely because it's nominally
  /// shared (a household can exist with only its owner as a member, e.g.
  /// right after the first invite is generated but before anyone redeems it).
  bool _hasOtherMembers(ShoppingList list) {
    final String? householdId = list.householdId;
    if (householdId == null) return false;
    return (_memberCounts[householdId] ?? 0) > 1;
  }

  Future<void> _commitAdd() async {
    final String raw = _addController.text.trim();
    _addController.clear();
    if (raw.isEmpty) {
      return;
    }
    final ShoppingList created = await widget.services.listRepository.create(raw);
    if (!mounted) {
      return;
    }
    setState(() => _lists.add(created));
  }

  Future<void> _open(ShoppingList list) async {
    if (widget.onOpenList != null) {
      widget.onOpenList!(list);
      return;
    }
    // If the list was deleted while open, ShoppingListPage pops carrying the
    // deleted list back, so its undo toast can be offered here instead
    // (FR-018, Acceptance Scenario 2 — the user is returned to Lists Home).
    final ShoppingList? deleted = await Navigator.of(context).push<ShoppingList?>(
      MaterialPageRoute<ShoppingList?>(builder: (_) => ShoppingListPage(services: widget.services, list: list)),
    );
    await _load();
    if (deleted != null && mounted) {
      showUndoForDeletedList(deleted);
    }
  }

  /// Reloads this page's list data — public so `RootShellPage` can trigger a
  /// refresh (via a `GlobalKey<ListsHomePageState>`) after a list is deleted
  /// from `ShoppingListPage` embedded as tab content, mirroring what `_open`
  /// already did for the push-based fallback path above.
  Future<void> refresh() => _load();

  /// Surfaces the deleted-list undo toast — public for the same reason as
  /// [refresh], called by `RootShellPage` when `ShoppingListPage.onDeleted`
  /// fires.
  void showUndoForDeletedList(ShoppingList deleted) {
    _clearPendingUndo();
    setState(() => _pendingUndoList = deleted);
    _undoTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(_clearPendingUndo);
      }
    });
  }

  Future<void> _openActions(ShoppingList list) async {
    // Everything the sheet needs is already in memory — the double tap opens it with zero
    // awaits so it feels instant. `_deviceId` is populated by `_load()` before any row is
    // rendered (the `_isLoading` spinner is up until then). The Alexa status is the persisted
    // single source of truth (spec 012 follow-up: `hydrate()` seeds it on cold start); a
    // background refresh keeps it current for the *next* open without blocking this one.
    final bool isOwner = list.isOwnedByDevice(_deviceId);
    final AlexaConnectionService alexa = widget.services.alexaConnectionService;
    unawaited(alexa.maybeRefresh());

    final VoiceLinkStatus? status = alexa.status.value;
    final DrawerAlexaState alexaState = drawerAlexaState(status, list.householdId);

    await showListActionsSheet(
      context,
      currentName: list.name,
      isOwner: isOwner,
      rename: (String name) => widget.services.listRepository.rename(list.id, name),
      generateInvite: (String inviteeLabel) => widget.services.inviteService.generateInvite(list.id, inviteeLabel),
      viewerDeviceId: _deviceId,
      loadCollaborators: () => _loadCollaboratorsPreview(list),
      delete: () => _deleteList(list),
      duplicate: (DuplicateListMode mode) => widget.services.listRepository.duplicate(list.id, mode),
      alexaState: alexaState,
      alexaEmail: status?.email,
      otherListName: status?.designatedListName,
      offline: widget.services.connectivityService.isOffline.value,
      connectToAlexa: () => _connectToAlexa(list),
      useThisListForAlexa: () => _designateVoiceList(list),
      stopUsingThisListForAlexa: () => _stopUsingVoiceList(list),
    );
    await _load();
  }

  Future<void> _connectToAlexa(ShoppingList list) => launchAlexaConnectFlow(
        context,
        services: widget.services,
        entryPoint: ConnectEntryPoint.list,
        originatingListId: list.householdId ?? list.id,
        originatingListName: list.name,
        onNeedsVoiceList: () async {
          if (mounted) await _designateVoiceList(list);
        },
      );

  Future<void> _designateVoiceList(ShoppingList list) async {
    try {
      await widget.services.alexaConnectionService
          .designateVoiceList(list.id, from: AnalyticsEntryPoint.listDrawer);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${list.name}" is now your Alexa voice list.')),
      );
    } catch (e) {
      _showAlexaError(e);
    }
  }

  Future<void> _stopUsingVoiceList(ShoppingList list) async {
    try {
      await widget.services.alexaConnectionService.stopUsingVoiceList(from: AnalyticsEntryPoint.listDrawer);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${list.name}" is no longer your Alexa voice list.')),
      );
    } catch (e) {
      _showAlexaError(e);
    }
  }

  void _showAlexaError(Object e) {
    final String msg = friendlyAlexaError(e, where: 'ListsHomePage/Alexa');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _deleteList(ShoppingList list) async {
    _clearPendingUndo();
    await widget.services.listRepository.delete(list.id);
    if (!mounted) {
      return;
    }
    setState(() {
      _lists.removeWhere((ShoppingList l) => l.id == list.id);
      _pendingUndoList = list;
    });
    _undoTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(_clearPendingUndo);
      }
    });
  }

  void _clearPendingUndo() {
    _undoTimer?.cancel();
    _undoTimer = null;
    _pendingUndoList = null;
  }

  Future<void> _undoDelete() async {
    final ShoppingList? list = _pendingUndoList;
    _clearPendingUndo();
    if (list == null) {
      return;
    }
    await widget.services.listRepository.restore(list);
    if (!mounted) {
      return;
    }
    setState(() => _lists.add(list));
  }

  void _handleReorder(int oldIndex, int newIndex) {
    final ShoppingList dragged = _lists[oldIndex];
    setState(() {
      _lists.removeAt(oldIndex);
      final int clamped = newIndex.clamp(0, _lists.length);
      _lists.insert(clamped, dragged);
    });
    widget.services.listRepository.saveOrder(_lists.map((ShoppingList l) => l.id).toList());
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => SettingsPage(services: widget.services)),
    );
  }

  /// Loads the Active Collaborators preview embedded in the Share List
  /// sheet (STITCH-HANDOVER.md §6), reached from this page's double-tap
  /// actions sheet. `list.householdId` (unlike `ShoppingListPage`'s own
  /// version of this loader) is always current here — this page reloads
  /// its whole list from `_load()` right after the actions sheet closes
  /// (see `_openActions`), so there's no first-share-staleness gap to guard
  /// against re-reading disk for. `MembershipService.getMembers` already
  /// degrades gracefully to its last-known-good cache when offline.
  Future<List<FmCollaboratorPerson>> _loadCollaboratorsPreview(ShoppingList list) async {
    final String? householdId = list.householdId;
    if (householdId == null) {
      return <FmCollaboratorPerson>[
        FmCollaboratorPerson(id: _deviceId, label: 'You', isOwner: true, joinedAt: DateTime.now()),
      ];
    }
    final List<MembershipInfo> members = await widget.services.membershipService.getMembers(householdId);
    return members
        .map((MembershipInfo m) =>
            FmCollaboratorPerson(id: m.deviceId, label: m.label, isOwner: m.isOwner, joinedAt: m.joinedAt))
        .toList();
  }

  /// Opens the real collaborators sheet (spec 016, US2) for [list], which
  /// must already be shared. Fetches the current membership first — the
  /// sheet itself is stateless and caller-owned (see
  /// `FmCollaboratorsSheet`'s own doc comment) — then lets the owner remove
  /// someone or (if this device isn't the owner) leave.
  Future<void> _openCollaborators(ShoppingList list) async {
    final String? householdId = list.householdId;
    if (householdId == null) {
      return;
    }
    List<MembershipInfo> members = await widget.services.membershipService.getMembers(householdId);
    if (!mounted) {
      return;
    }
    final bool viewerIsOwner = list.isOwnedByDevice(_deviceId);

    Future<void> showNeedsConnection(BuildContext context) {
      return Future<void>.sync(() {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No network connection — try again once you\'re back online.')),
          );
        }
      });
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
            viewerIsOwner: viewerIsOwner,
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
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _topBar(),
            Expanded(child: _body()),
            _undoBar(),
            _addBar(),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 10, 10, 10),
      child: Row(
        children: <Widget>[
          const Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: 10),
              child: Text(
                'Shopping lists',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          _offlineIndicator(),
          _contextMenuButton(),
        ],
      ),
    );
  }

  /// A quiet "you're offline" glyph beside the title (spec 012 follow-up). The only surviving
  /// signal that an Alexa-status refresh can't reach the server — the drawer no longer nags with
  /// a "couldn't refresh" row; it just shows the last-known state.
  Widget _offlineIndicator() {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.services.connectivityService.isOffline,
      builder: (BuildContext context, bool offline, Widget? child) {
        if (!offline) return const SizedBox.shrink();
        return const Padding(
          padding: EdgeInsets.only(right: 6),
          child: Tooltip(
            message: 'No network connection',
            child: Icon(Icons.cloud_off, size: 18, color: AppColors.textMuted, semanticLabel: 'No network connection'),
          ),
        );
      },
    );
  }

  Widget _contextMenuButton() {
    return SizedBox(
      width: 36,
      height: 40,
      child: PopupMenuButton<String>(
        padding: EdgeInsets.zero,
        icon: const Icon(Icons.more_vert, color: AppColors.textMuted),
        color: AppColors.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 24,
        shadowColor: Colors.black.withValues(alpha: 0.55),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AppColors.borderStrong),
        ),
        constraints: const BoxConstraints(minWidth: 200),
        onSelected: (String value) {
          if (value == 'settings') {
            _openSettings();
          }
        },
        itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
          PopupMenuItem<String>(
            value: 'settings',
            height: 40,
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'Settings',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _undoBar() {
    if (_pendingUndoList == null) {
      return const SizedBox.shrink();
    }
    return GestureDetector(
      onTap: _undoDelete,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        color: AppColors.primary,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '"${_pendingUndoList!.name}" deleted',
                style: const TextStyle(color: AppColors.onAccentText, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            const Text(
              'UNDO',
              style: TextStyle(color: AppColors.onAccentText, fontWeight: FontWeight.bold, letterSpacing: 0.5, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_lists.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 80),
          child: RichText(
            textAlign: TextAlign.center,
            text: const TextSpan(
              style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold, color: Colors.white),
              children: <InlineSpan>[
                TextSpan(text: 'No lists yet'),
                TextSpan(text: '.', style: TextStyle(color: AppColors.primary)),
                TextSpan(
                  text: '\nAdd one below to get started.',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.normal, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      itemCount: _lists.length,
      onReorderItem: _handleReorder,
      onReorderStart: (int index) {
        HapticFeedback.lightImpact();
        setState(() => _draggingListId = _lists[index].id);
      },
      onReorderEnd: (_) => setState(() => _draggingListId = null),
      itemBuilder: (BuildContext context, int index) => _listRow(_lists[index], index, key: ValueKey<String>(_lists[index].id)),
    );
  }

  String _itemCountLabel(ShoppingList list) {
    final int total = list.items.length;
    if (total == 0) {
      return 'Empty';
    }
    final int done = list.items.where((item) => item.isPurchased).length;
    return '$done/$total items';
  }

  Widget _listRow(ShoppingList list, int index, {required Key key}) {
    final bool dragging = _draggingListId == list.id;
    final bool owned = list.isOwnedByDevice(_deviceId);
    final bool shared = list.householdId != null;
    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 10),
      child: _SwipeTeaseRow(
        child: InkWell(
          onTap: () => _open(list),
          onDoubleTap: () => _openActions(list),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceCard,
              border: Border.all(color: AppColors.borderStrong, width: 1),
            ),
            padding: const EdgeInsets.all(16),
            child: Row(
              spacing: 12,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        list.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          _itemCountLabel(list),
                          style: const TextStyle(
                            fontFamily: monoFont,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textMuted,
                            fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (shared)
                  if (owned)
                    if (_hasOtherMembers(list)) _sharedBadge(list)
                    else
                      const SizedBox.shrink()
                  else
                    _ownerBadge(),
                ReorderableDelayedDragStartListener(
                  index: index,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(child: _dragHandle(dragging)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Green while actively being dragged (the sole visual cue a reorder is in
  /// progress, alongside the card's own lift/scale) — dim gray otherwise.
  Widget _dragHandle(bool dragging) {
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: dragging ? AppColors.primary : AppColors.textFaintest),
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeInOut,
      builder: (BuildContext context, Color? color, Widget? child) {
        return Icon(Icons.drag_indicator, size: 18, color: color);
      },
    );
  }

  /// A list shared with this device by someone else (FR-031) — informational
  /// only, never tappable, and never reveals who the owner is.
  Widget _ownerBadge() {
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.appBackground,
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: const Icon(Icons.login, size: 16, color: AppColors.accentYellow),
    );
  }

  /// A list this device owns and has shared with others (FR-024) — tapping
  /// it opens the (owner-only) collaborators view.
  Widget _sharedBadge(ShoppingList list) {
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: () => _openCollaborators(list),
      child: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.appBackground,
          border: Border.all(color: AppColors.borderStrong),
        ),
        child: const Icon(Icons.people, size: 16, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _addBar() {
    final bool canAdd = _addController.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: const BoxDecoration(
        color: AppColors.appBackground,
        border: Border(top: BorderSide(color: AppColors.borderStrong, width: 1)),
      ),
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
                onSubmitted: (_) => _commitAdd(),
                textInputAction: TextInputAction.done,
                style: const TextStyle(color: Colors.white, fontSize: 17),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'Add a list…',
                  hintStyle: TextStyle(color: AppColors.textFaint),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: canAdd ? _commitAdd : null,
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
              child: const Icon(Icons.add, color: AppColors.onAccentText),
            ),
          ),
        ],
      ),
    );
  }
}

/// A bounded, always-reverting horizontal swipe "tease" — moves slightly in
/// whichever direction the user drags, clamped to [_maxOffset], and snaps
/// back with a small overshoot ("shake") on release. Never bound to any
/// action (Acceptance Scenario 6) — unlike swiping an Item/Category row.
class _SwipeTeaseRow extends StatefulWidget {
  const _SwipeTeaseRow({required this.child});

  final Widget child;

  @override
  State<_SwipeTeaseRow> createState() => _SwipeTeaseRowState();
}

class _SwipeTeaseRowState extends State<_SwipeTeaseRow> with SingleTickerProviderStateMixin {
  static const double _maxOffset = 48;

  double _offset = 0;
  late final AnimationController _snapController;
  Animation<double>? _snapAnimation;

  @override
  void initState() {
    super.initState();
    // Created eagerly here (not as a `late final` field initializer) so it
    // always exists by the time dispose() runs — a row that's never dragged
    // would otherwise lazily create (and immediately need to dispose) a
    // ticker on an already-deactivating widget.
    _snapController = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  }

  @override
  void dispose() {
    _snapController.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    setState(() {
      _offset = (_offset + details.delta.dx).clamp(-_maxOffset, _maxOffset);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    HapticFeedback.lightImpact();
    final double start = _offset;
    _snapAnimation = Tween<double>(begin: start, end: 0).animate(
      CurvedAnimation(parent: _snapController, curve: Curves.elasticOut),
    )..addListener(() {
        setState(() => _offset = _snapAnimation!.value);
      });
    _snapController
      ..reset()
      ..forward();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      child: Transform.translate(offset: Offset(_offset, 0), child: widget.child),
    );
  }
}
