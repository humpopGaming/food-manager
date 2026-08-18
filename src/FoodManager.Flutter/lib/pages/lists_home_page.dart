import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../models/shopping_list.dart';
import '../services/app_services.dart';
import '../services/household_repository.dart' show VoiceLinkStatus;
import '../services/list_repository.dart' show DuplicateListMode;
import '../theme.dart';
import 'list_actions_sheet.dart';
import 'settings_page.dart';
import 'shopping_list_page.dart';

/// Top-level entry point (FR-014): create, switch between, and reorder
/// Shopping Lists. Single-tap opens a list (FR-003); press-and-hold-then-drag
/// reorders lists (FR-015); a bounded swipe "tease" always reverts and never
/// deletes/completes anything (Acceptance Scenario 6). Replaces the old
/// fixed 3-tab bottom navigation.
class ListsHomePage extends StatefulWidget {
  const ListsHomePage({required this.services, super.key});

  final AppServices services;

  @override
  State<ListsHomePage> createState() => _ListsHomePageState();
}

class _ListsHomePageState extends State<ListsHomePage> {
  List<ShoppingList> _lists = <ShoppingList>[];
  bool _isLoading = true;
  String _deviceId = '';
  String? _draggingListId;

  // Replaces the old ad hoc `_undoTimer`/`_pendingUndoList` fields —
  // `FmToastHost` owns the dismiss timer/countdown-bar state now (spec 008,
  // ToastNotifications.md). `_undoList` is kept separately (not inside the
  // toast controller) purely so `_undoDelete()` still knows which list to
  // restore when the toast's Undo action fires. This also fixes a
  // pre-existing fidelity gap: the old `_undoBar()` had no draining
  // countdown bar at all (unlike `shopping_list_page.dart`'s equivalent) —
  // see `ToastNotifications.md` §9, decision 7.
  final FmToastController _toastController = FmToastController();
  ShoppingList? _undoList;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _toastController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final String deviceId =
        (await widget.services.householdRepository.read()).deviceId;
    final List<ShoppingList> lists =
        await widget.services.listRepository.getAllOrdered();
    if (!mounted) {
      return;
    }
    setState(() {
      _lists = lists;
      _deviceId = deviceId;
      _isLoading = false;
    });
  }

  /// [name] arrives already trimmed and title-cased —
  /// [FmAddListBar] applies the prototype's `titleCase` transform (and
  /// clears its own field) before invoking this, per the extraction spec's
  /// data-behavior section.
  Future<void> _commitAdd(String name) async {
    final ShoppingList created =
        await widget.services.listRepository.create(name);
    if (!mounted) {
      return;
    }
    setState(() => _lists.add(created));
  }

  Future<void> _open(ShoppingList list) async {
    // If the list was deleted while open, ShoppingListPage pops carrying the
    // deleted list back, so its undo toast can be offered here instead
    // (FR-018, Acceptance Scenario 2 — the user is returned to Lists Home).
    final ShoppingList? deleted =
        await Navigator.of(context).push<ShoppingList?>(
      MaterialPageRoute<ShoppingList?>(
          builder: (_) =>
              ShoppingListPage(services: widget.services, list: list)),
    );
    await _load();
    if (deleted != null && mounted) {
      _undoList = deleted;
      _toastController.show(
        FmToastSpec.undo(text: '"${deleted.name}" deleted', onUndo: _undoDelete),
      );
    }
  }

  Future<void> _openActions(ShoppingList list) async {
    final String deviceId =
        (await widget.services.householdRepository.read()).deviceId;
    final bool isSignedIn =
        widget.services.googleSignInService.currentAccount != null;

    // Fetched fresh on every open (not cached in page state) so it can't go stale after
    // designating/unlinking from a different list's sheet in the same session.
    bool isDesignatedVoiceList = false;
    if (isSignedIn && list.householdId != null) {
      final String? idToken =
          await widget.services.googleSignInService.idToken();
      if (idToken != null) {
        final VoiceLinkStatus status = await widget.services.householdRepository
            .fetchVoiceLinkStatus(idToken);
        isDesignatedVoiceList =
            status.designatedHouseholdId == list.householdId;
      }
    }
    if (!mounted) {
      return;
    }

    await showListActionsSheet(
      context,
      currentName: list.name,
      isOwner: list.isOwnedByDevice(deviceId),
      isSignedIn: isSignedIn,
      isDesignatedVoiceList: isDesignatedVoiceList,
      rename: (String name) =>
          widget.services.listRepository.rename(list.id, name),
      generateInvite: (String inviteeLabel) =>
          widget.services.inviteService.generateInvite(list.id, inviteeLabel),
      delete: () => _deleteList(list),
      duplicate: (DuplicateListMode mode) =>
          widget.services.listRepository.duplicate(list.id, mode),
      designateVoiceList: isSignedIn ? () => _designateVoiceList(list) : null,
      unlinkVoiceList: isSignedIn ? () => _unlinkVoiceList(list) : null,
    );
    await _load();
  }

  Future<void> _designateVoiceList(ShoppingList list) async {
    final String? idToken = await widget.services.googleSignInService.idToken();
    if (idToken == null || !mounted) {
      return;
    }
    await widget.services.householdRepository
        .designateVoiceList(idToken, list.id);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('"${list.name}" is now your Alexa voice list.')),
    );
  }

  Future<void> _unlinkVoiceList(ShoppingList list) async {
    final String? idToken = await widget.services.googleSignInService.idToken();
    if (idToken == null || !mounted) {
      return;
    }
    await widget.services.householdRepository.unlinkVoiceList(idToken);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text('"${list.name}" is no longer your Alexa voice list.')),
    );
  }

  Future<void> _deleteList(ShoppingList list) async {
    await widget.services.listRepository.delete(list.id);
    if (!mounted) {
      return;
    }
    setState(() {
      _lists.removeWhere((ShoppingList l) => l.id == list.id);
    });
    _undoList = list;
    _toastController.show(
      FmToastSpec.undo(text: '"${list.name}" deleted', onUndo: _undoDelete),
    );
  }

  Future<void> _undoDelete() async {
    final ShoppingList? list = _undoList;
    _undoList = null;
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
    widget.services.listRepository
        .saveOrder(_lists.map((ShoppingList l) => l.id).toList());
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
          builder: (_) => SettingsPage(services: widget.services)),
    );
  }

  // TODO(FR-025): wire up to the real members drawer once it exists; for now
  // this badge is at least tappable and gives feedback rather than doing nothing.
  void _openCollaborators(ShoppingList list) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Collaborators view is not built yet.')),
    );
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
            FmToastHost(controller: _toastController),
            _addBar(),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return FmTopNavBar(
      title: 'Shopping lists',
      menuOptions: <FmTopNavBarMenuOption>[
        FmTopNavBarMenuOption(label: 'Settings', onSelect: _openSettings),
      ],
    );
  }

  Widget _body() {
    if (_isLoading) {
      return const Center(
          child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_lists.isEmpty) {
      return const Center(child: FmListsHomeEmptyState());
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
      itemBuilder: (BuildContext context, int index) => _listRow(
          _lists[index], index,
          key: ValueKey<String>(_lists[index].id)),
    );
  }

  Widget _listRow(ShoppingList list, int index, {required Key key}) {
    final bool dragging = _draggingListId == list.id;
    final bool owned = list.isOwnedByDevice(_deviceId);
    final bool shared = list.householdId != null;
    final FmListRowBadge badge = !shared
        ? FmListRowBadge.none
        : (owned ? FmListRowBadge.shared : FmListRowBadge.ownedByOther);
    final int total = list.items.length;
    final int done = list.items.where((item) => item.isPurchased).length;
    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 10),
      child: _SwipeTeaseRow(
        child: FmListRow(
          index: index,
          name: list.name,
          itemCount: total,
          checkedCount: done,
          badge: badge,
          dragging: dragging,
          onTap: () => _open(list),
          onDoubleTap: () => _openActions(list),
          onBadgeTap:
              badge == FmListRowBadge.shared ? () => _openCollaborators(list) : null,
        ),
      ),
    );
  }

  Widget _addBar() {
    return FmAddListBar(onSubmit: _commitAdd);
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

class _SwipeTeaseRowState extends State<_SwipeTeaseRow>
    with SingleTickerProviderStateMixin {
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
    _snapController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 260));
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
      child:
          Transform.translate(offset: Offset(_offset, 0), child: widget.child),
    );
  }
}
