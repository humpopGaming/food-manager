import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/shopping_list.dart';
import '../services/alexa_connection_service.dart'
    show AlexaConnectionService, AlexaNotSignedInException, DrawerAlexaState, drawerAlexaState;
import '../services/analytics_service.dart' show AnalyticsEntryPoint;
import '../services/app_services.dart';
import '../services/household_repository.dart' show VoiceLinkStatus;
import '../services/list_repository.dart' show DuplicateListMode;
import '../services/session_token_store.dart' show ConnectEntryPoint;
import '../theme.dart';
import 'alexa_connect_flow.dart';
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
  final TextEditingController _addController = TextEditingController();

  List<ShoppingList> _lists = <ShoppingList>[];
  bool _isLoading = true;
  String _deviceId = '';
  String? _draggingListId;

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
    // If the list was deleted while open, ShoppingListPage pops carrying the
    // deleted list back, so its undo toast can be offered here instead
    // (FR-018, Acceptance Scenario 2 — the user is returned to Lists Home).
    final ShoppingList? deleted = await Navigator.of(context).push<ShoppingList?>(
      MaterialPageRoute<ShoppingList?>(builder: (_) => ShoppingListPage(services: widget.services, list: list)),
    );
    await _load();
    if (deleted != null && mounted) {
      _clearPendingUndo();
      setState(() => _pendingUndoList = deleted);
      _undoTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) {
          setState(_clearPendingUndo);
        }
      });
    }
  }

  Future<void> _openActions(ShoppingList list) async {
    final String deviceId = (await widget.services.householdRepository.read()).deviceId;
    if (!mounted) return;
    final bool isOwner = list.isOwnedByDevice(deviceId);

    // Open the sheet from the cached single-source-of-truth status (spec 012, research.md §7) and
    // refresh in the background: awaiting the refresh here blocked rename/duplicate/delete for up
    // to ~20s while offline (F, regresses FR-028). Only block when there is no cached status at all
    // (first ever open) so the sheet has something to render; a failure then just leaves it stale.
    final AlexaConnectionService alexa = widget.services.alexaConnectionService;
    if (alexa.status.value == null) {
      await alexa.refresh();
      if (!mounted) return;
    } else {
      unawaited(alexa.refresh());
    }
    final VoiceLinkStatus? status = alexa.status.value;
    final DrawerAlexaState alexaState = drawerAlexaState(status, list.householdId);

    await showListActionsSheet(
      context,
      currentName: list.name,
      isOwner: isOwner,
      rename: (String name) => widget.services.listRepository.rename(list.id, name),
      generateInvite: (String inviteeLabel) => widget.services.inviteService.generateInvite(list.id, inviteeLabel),
      delete: () => _deleteList(list),
      duplicate: (DuplicateListMode mode) => widget.services.listRepository.duplicate(list.id, mode),
      alexaState: alexaState,
      alexaEmail: status?.email,
      otherListName: status?.designatedListName,
      alexaStatusStale: status?.isStale ?? false,
      connectToAlexa: () => _connectToAlexa(list),
      useThisListForAlexa: () => _designateVoiceList(list),
      stopUsingThisListForAlexa: () => _stopUsingVoiceList(list),
      retryAlexaStatus: () => _openActions(list),
    );
    await _load();
  }

  Future<void> _connectToAlexa(ShoppingList list) async {
    widget.services.alexaConnectionService.beginConnect(
      entryPoint: ConnectEntryPoint.list,
      originatingListId: list.householdId ?? list.id,
      originatingListName: list.name,
    );
    await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => AlexaConnectFlowPage(
          connectionService: widget.services.alexaConnectionService,
          analytics: widget.services.analyticsService,
          entryPoint: ConnectEntryPoint.list,
          originatingListId: list.householdId ?? list.id,
          originatingListName: list.name,
        ),
      ),
    );
    await widget.services.alexaConnectionService.refresh();
    // By-identity fallback links without designating (F-LOW3) — prompt for this list.
    if (mounted && widget.services.alexaConnectionService.needsVoiceListPrompt) {
      await _designateVoiceList(list);
    }
  }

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
    debugPrint('[ListsHomePage/Alexa] $e');
    if (!mounted) return;
    final String msg = e is AlexaNotSignedInException
        ? 'Sign in with Google first to use Alexa.'
        : "Couldn't reach Alexa. Check your connection and try again.";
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
          _contextMenuButton(),
        ],
      ),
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
                if (shared) (owned ? _sharedBadge(list) : _ownerBadge()),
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
