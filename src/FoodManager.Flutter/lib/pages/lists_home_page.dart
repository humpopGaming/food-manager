import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../design/design.dart';
import '../models/shopping_list.dart';
import 'shared_list_actions.dart';
import '../services/alexa_connection_service.dart'
    show AlexaConnectionService, DrawerAlexaState, drawerAlexaState, friendlyAlexaError;
import '../services/analytics_service.dart' show AnalyticsEntryPoint;
import '../services/app_services.dart';
import '../services/invite_link_service.dart' show inviteShareMessage;
import 'paywall_page.dart';
import '../services/entitlement_service.dart' show Feature;
import '../services/feature_tips_service.dart';
import '../services/guided_tour_service.dart';
import 'feature_tip_slot.dart';
import '../services/household_repository.dart' show VoiceLinkStatus;
import '../services/invite_service.dart' show InviteResult;
import '../services/list_repository.dart' show DuplicateListMode;
import '../services/membership_service.dart';
import '../services/session_token_store.dart' show ConnectEntryPoint;
import 'alexa_connect_launcher.dart';
import 'duplicate_list_sheet.dart';
import 'settings_page.dart';
import 'shopping_list_page.dart';
import '../design/core/app_mark.dart';

/// Which lists show — Personal/Shared derived straight from
/// `ShoppingList.householdId` (STITCH-HANDOVER.md §13/§14). Stitch's own
/// mock also has an "Archived" pill and a "Re-open list" affordance for a
/// 100%-complete list — omitted: this app has no archive concept at all
/// (a list is only ever active or deleted, never archived), so a pill that
/// always shows zero results would be a fake affordance, not a restyle.
enum _ListsFilter { all, personal, shared }

/// Top-level entry point (FR-014): create, switch between, and reorder
/// Shopping Lists. Single-tap opens a list (FR-003); press-and-hold-then-drag
/// reorders lists (FR-015); a bounded swipe "tease" always reverts and never
/// deletes/completes anything (Acceptance Scenario 6). Replaces the old
/// fixed 3-tab bottom navigation.
///
/// App redesign (Stitch, spec 014, STITCH-HANDOVER.md §13/§14): rebuilt from
/// scratch against the "My Lists - All Lists Directory" screen
/// (`.gstack/browse-reports/stitch-check/html/my-lists.html`) — this page was
/// previously dark/pre-Stitch. Renders light regardless of the app's ambient
/// (dark) theme via a local `Theme` wrapper, same gap-avoidance pattern every
/// other redesigned page/sheet already established.
///
/// Deviations from the real markup, each a deliberate call (checked with the
/// user 2026-09-15/16 round 13 setup), not a silent invention:
/// - List creation moved to a top "Start a Fresh List" prompt card (icon
///   badge + heading + inline name field + Create button), replacing the
///   previous bottom add-bar entirely — matches Stitch's own layout exactly,
///   per the user's explicit choice over keeping creation at the bottom.
/// - The "Archived" filter pill, "Re-open list" affordance, per-card
///   "Recipe Linked"/similar tags, and the "Browse Saved Recipes" banner are
///   all omitted — none have real backing data (no archive concept, no
///   Recipes feature yet — `recipes_page.dart` is still "Coming soon"), per
///   the user's explicit choice. "All Lists"/"Personal"/"Shared" filter
///   pills are kept (real, from `householdId`), as are per-list progress
///   bars (real, from actual item/purchased counts).
/// - Each list card shows an `FmListBadge`: the list name's initials in the
///   background/letter/outline colours chosen in the Edit List sheet (lists
///   are usually one per supermarket; letters stand in for store logos).
/// - No "who last updated it" attribution (Stitch's "• Sarah" author tag) —
///   this app's `ShoppingList` has no per-edit attribution data, only
///   `updatedAt`. Subtitle shows a real relative-time label instead.
/// - The existing owner/shared collaborator badges (tappable, opens
///   `FmCollaboratorsSheet`) and the drag-handle-driven reorder (FR-015) are
///   both kept even though Stitch's own screen shows neither — real,
///   already-shipped functionality this redesign isn't dropping just
///   because the mock is silent about it (same precedent Manage Categories'
///   reorder capability already established).
/// - The double-tap destination (was the dark `ListActionsSheet`, spec
///   014 round 14) is now `FmEditListSheet` (STITCH-HANDOVER.md §15/§16),
///   built against the "Edit List Sheet" Stitch screen — a strict superset
///   of the old sheet (name + new icon/color customization + duplicate +
///   share + Alexa + delete, all in one place), so the old one was retired
///   rather than kept alongside a second, competing destination.
class ListsHomePage extends StatefulWidget {
  const ListsHomePage({required this.services, this.onOpenList, this.onOpenSettings, super.key});

  final AppServices services;

  /// When provided (by `RootShellPage`, so the bottom nav bar stays visible
  /// while a list is open — STITCH-HANDOVER.md's nav-model decision,
  /// 2026-09-15), opening a list calls this instead of pushing
  /// `ShoppingListPage` onto the app `Navigator`. Null falls back to the
  /// original push-based behavior (e.g. `lists_home_page_navigate_test.dart`
  /// pumps this page standalone, with no shell above it to supply one).
  final ValueChanged<ShoppingList>? onOpenList;

  /// Set by [RootShellPage] to switch to the Settings tab (keeping the
  /// bottom nav bar visible) instead of pushing [SettingsPage] onto the app
  /// `Navigator`, which would cover the shell full-screen, bar included.
  /// Null falls back to the original push-based behavior (standalone tests).
  final VoidCallback? onOpenSettings;

  @override
  State<ListsHomePage> createState() => ListsHomePageState();
}

class ListsHomePageState extends State<ListsHomePage> {
  final TextEditingController _addController = TextEditingController();

  List<ShoppingList> _lists = <ShoppingList>[];
  bool _isLoading = true;
  String _deviceId = '';
  String? _draggingListId;
  _ListsFilter _filter = _ListsFilter.all;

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
    widget.services.guidedTour.current.addListener(_onTourStep);
    widget.services.guidedTour.typed.addListener(_onTourTyping);
  }

  // The first list card carries the tour's spotlight key only during its step, so the key is never
  // on two widgets at once (a card being dragged is built twice).
  void _onTourStep() {
    if (mounted) setState(() {});
  }

  /// The tour's example list name, typed into the new-list field during its step and cleared after.
  /// Never submitted.
  String? _tourText;

  void _onTourTyping() {
    if (!mounted) return;
    final bool onStep = widget.services.guidedTour.current.value?.target == TourTarget.addList;
    final String typed = widget.services.guidedTour.typed.value;
    if (onStep && typed.isNotEmpty) {
      _tourText = typed;
      _addController.text = typed;
    } else if (_tourText != null) {
      if (_addController.text == _tourText) _addController.clear();
      _tourText = null;
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.services.guidedTour.current.removeListener(_onTourStep);
    widget.services.guidedTour.typed.removeListener(_onTourTyping);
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
    unawaited(widget.services.onboardingMilestoneTracker.recordListCreated());
    unawaited(widget.services.featureTips.markUsed(AppFeature.createList));
    if (!mounted) {
      return;
    }
    // Light tick confirms the new list now exists (MOTION-HAPTICS-SOUND-
    // AUDIT.md §3) without the user having to visually hunt for its card.
    HapticFeedback.selectionClick();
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
      MaterialPageRoute<ShoppingList?>(
        settings: const RouteSettings(name: '/shopping-list'),
        builder: (_) => ShoppingListPage(services: widget.services, list: list),
      ),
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

  /// STITCH-HANDOVER.md §15/§16: `FmEditListSheet` supersedes the old dark
  /// `ListActionsSheet` (now deleted) — a strict superset (name + icon/color
  /// customization + duplicate + share + Alexa + delete, all in one place).
  Future<void> _openActions(ShoppingList list) async {
    unawaited(widget.services.featureTips.markUsed(AppFeature.editList));
    // Everything the sheet needs is already in memory — the double tap opens it with zero
    // awaits so it feels instant. `_deviceId` is populated by `_load()` before any row is
    // rendered (the `_isLoading` spinner is up until then). The Alexa status is the persisted
    // single source of truth (spec 012 follow-up: `hydrate()` seeds it on cold start); a
    // background refresh keeps it current for the *next* open without blocking this one.
    final bool isOwner = list.isOwnedByDevice(_deviceId);
    final AlexaConnectionService alexa = widget.services.alexaConnectionService;
    unawaited(alexa.maybeRefresh());

    // The sheet is modal, so a snackbar raised from here would sit behind it: everything the Alexa
    // card needs — current state, progress, and a failure — goes through this value instead, which
    // is kept current while the sheet is open (the same single source of truth Settings reads).
    String? householdId = list.householdId;
    bool busy = false;
    String? error;
    bool sheetOpen = true;
    FmEditListAlexaView currentView() {
      final VoiceLinkStatus? status = alexa.status.value;
      return FmEditListAlexaView(
        state: _mapAlexaState(drawerAlexaState(status, householdId)),
        email: status?.email,
        otherListName: status?.designatedListName,
        offline: widget.services.connectivityService.isOffline.value,
        busy: busy,
        errorMessage: error,
      );
    }

    final ValueNotifier<FmEditListAlexaView> alexaView = ValueNotifier<FmEditListAlexaView>(currentView());
    void refreshView() {
      if (sheetOpen) alexaView.value = currentView();
    }

    alexa.status.addListener(refreshView);

    /// Runs one change to the voice list with progress and failure shown inside the sheet. Once the
    /// sheet has been closed there is nothing to show it in, so the outcome becomes a snackbar.
    Future<void> change(Future<void> Function() action, {required String done}) async {
      busy = true;
      error = null;
      refreshView();
      try {
        await action();
        if (!sheetOpen && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
        }
      } catch (e) {
        final String message = friendlyAlexaError(e, where: 'ListsHomePage/Alexa');
        if (sheetOpen) {
          error = message;
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
        }
      } finally {
        busy = false;
        refreshView();
      }
    }

    Future<void> useThisList() => change(() async {
          householdId = await alexa.designateVoiceList(list.id, from: AnalyticsEntryPoint.listDrawer);
        }, done: '"${list.name}" is now your Alexa voice list.');

    // Chained (not `unawaited`) and captured here so `_load()` below can
    // await it — otherwise `_load()`'s `getAllOrdered()` can race ahead of
    // the still-in-flight disk write and immediately overwrite the local
    // `_lists` with stale (pre-save) data, silently discarding the icon/
    // color/name just committed.
    Future<void>? pendingSave;
    await showFmEditListSheet(
      context,
      currentName: list.name,
      currentColor: list.color,
      currentTextColor: list.textColor,
      currentOutlineColor: list.outlineColor,
      isOwner: isOwner,
      onSave: (FmEditListResult result) {
        setState(() {
          list.name = result.name;
          list.color = result.color;
          list.textColor = result.textColor;
          list.outlineColor = result.outlineColor;
        });
        pendingSave = widget.services.listRepository.rename(list.id, result.name).then(
              (_) => widget.services.listRepository.updateAppearance(
                list.id,
                color: result.color,
                textColor: result.textColor,
                outlineColor: result.outlineColor,
              ),
            );
      },
      premium: widget.services.entitlementService.has(Feature.moreIcons),
      onLockedTap: () async {
        final bool? subscribed = await Navigator.of(context).push<bool>(
          MaterialPageRoute<bool>(builder: (_) => PaywallPage(entitlement: widget.services.entitlementService)),
        );
        return subscribed == true;
      },
      onDuplicate: () => unawaited(_handleDuplicate(list)),
      onDelete: () => unawaited(_deleteList(list)),
      onShare: isOwner ? () => unawaited(_openShareList(list)) : null,
      onLeave: isOwner || list.householdId == null ? null : () => unawaited(_leaveList(list)),
      alexaView: alexaView,
      onConnectToAlexa: () => unawaited(_connectToAlexa(list, onNeedsVoiceList: useThisList)),
      onUseThisListForAlexa: () => unawaited(useThisList()),
      onStopUsingThisListForAlexa: () => unawaited(change(
        () => alexa.stopUsingVoiceList(from: AnalyticsEntryPoint.listDrawer),
        done: '"${list.name}" is no longer your Alexa voice list.',
      )),
    );
    sheetOpen = false;
    alexa.status.removeListener(refreshView);
    alexaView.dispose();
    if (pendingSave != null) {
      await pendingSave;
    }
    await _load();
  }

  FmEditListAlexaState _mapAlexaState(DrawerAlexaState state) {
    switch (state) {
      case DrawerAlexaState.notConnected:
        return FmEditListAlexaState.notConnected;
      case DrawerAlexaState.thisList:
        return FmEditListAlexaState.thisList;
      case DrawerAlexaState.otherList:
        return FmEditListAlexaState.otherList;
      case DrawerAlexaState.noListChosen:
        return FmEditListAlexaState.noListChosen;
    }
  }

  Future<void> _handleDuplicate(ShoppingList list) async {
    final DuplicateListMode? mode = await showDuplicateListSheet(context);
    if (mode == null) {
      return;
    }
    await widget.services.listRepository.duplicate(list.id, mode);
    if (!mounted) {
      return;
    }
    await _load();
  }

  Future<void> _openShareList(ShoppingList list) {
    unawaited(widget.services.featureTips.markUsed(AppFeature.shareList));
    return _showShareListSheet(list);
  }

  Future<void> _showShareListSheet(ShoppingList list) => showFmShareListSheet(
        context,
        listName: list.name,
        viewerDeviceId: _deviceId,
        onRemovePerson: (FmCollaboratorPerson person) async {
          // Read from storage: the first invite of this sheet may only just have shared the list.
          final String? householdId = (await widget.services.listRepository.getById(list.id)).householdId;
          if (householdId == null || !mounted) return false;
          return removeListMember(context, widget.services, householdId, person.id);
        },
        generateInvite: (String recipientName) async {
          final InviteResult result;
          try {
            result = await widget.services.inviteService.generateInvite(list.id, recipientName);
          } catch (error, stack) {
            widget.services.errorReportingService.report(error, stack, 'share.generate_invite');
            rethrow;
          }
          return FmShareInviteResult(code: result.inviteCode, expiresAt: result.expiresAt);
        },
        loadCollaborators: () => _loadCollaboratorsPreview(list),
        onShareText: (String code) => unawaited(SharePlus.instance.share(ShareParams(text: inviteShareMessage(code)))),
        onShareWhatsApp: (String code) =>
            unawaited(SharePlus.instance.share(ShareParams(text: inviteShareMessage(code)))),
        onCopyCode: (String code) => unawaited(Clipboard.setData(ClipboardData(text: code))),
      );

  Future<void> _connectToAlexa(ShoppingList list, {Future<void> Function()? onNeedsVoiceList}) =>
      launchAlexaConnectFlow(
        context,
        services: widget.services,
        entryPoint: ConnectEntryPoint.list,
        originatingListId: list.householdId ?? list.id,
        originatingListName: list.name,
        onNeedsVoiceList: () async {
          if (!mounted) return;
          await (onNeedsVoiceList?.call() ?? _designateVoiceList(list));
        },
      );

  Future<void> _designateVoiceList(ShoppingList list) async {
    try {
      await widget.services.alexaConnectionService.designateVoiceList(list.id, from: AnalyticsEntryPoint.listDrawer);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${list.name}" is now your Alexa voice list.')),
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

  Future<void> _leaveList(ShoppingList list) async {
    if (!await showFmLeaveListDialog(context, listName: list.name) || !mounted) return;
    if (await leaveSharedList(context, widget.services, list.householdId!, list.name) && mounted) {
      await _load();
    }
  }

  Future<void> _deleteList(ShoppingList list) async {
    _clearPendingUndo();
    // Before the Delete is saved, and not waited for (spec 033).
    unawaited(widget.services.categorisationTelemetryService.itemsDiscarded(list.id, list.items));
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

  /// `SliverReorderableList.onReorder`'s raw (unadjusted) index convention:
  /// when the item moves down the list, `newIndex` is measured against the
  /// list *before* the dragged item is removed, so it needs the classic
  /// off-by-one correction below before inserting into the post-removal list.
  void _handleReorder(int oldIndex, int newIndex) {
    final ShoppingList dragged = _lists[oldIndex];
    final int adjustedNewIndex = newIndex > oldIndex ? newIndex - 1 : newIndex;
    setState(() {
      _lists.removeAt(oldIndex);
      final int clamped = adjustedNewIndex.clamp(0, _lists.length);
      _lists.insert(clamped, dragged);
    });
    widget.services.listRepository.saveOrder(_lists.map((ShoppingList l) => l.id).toList());
  }

  void _openSettings() {
    if (widget.onOpenSettings != null) {
      widget.onOpenSettings!();
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/settings'),
        builder: (_) => SettingsPage(services: widget.services),
      ),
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
            FmCollaboratorPerson(id: m.memberId, label: m.label, isOwner: m.isOwner, isYou: m.isYou, joinedAt: m.joinedAt))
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
            viewerIsOwner: viewerIsOwner,
            listName: list.name,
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
              if (await leaveSharedList(context, widget.services, householdId, list.name) && context.mounted) {
                Navigator.of(context).maybePop();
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
                  _header(colors),
                  if (!_isLoading) FeatureTipSlot(services: widget.services, screen: TipScreen.listsHome),
                  Expanded(child: _body(colors)),
                  _undoBar(colors),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _header(FmColorScheme colors) {
    return Container(
      // Grows with the phone's text size instead of clipping (#154).
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest.withValues(alpha: 0.9),
        boxShadow: FmShadow.card,
      ),
      child: Row(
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
                  style:
                      TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: colors.primary),
                ),
                Text(
                  'My Lists',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: colors.onSurface),
                ),
              ],
            ),
          ),
          _offlineIndicator(colors),
          _contextMenuButton(colors),
          const SizedBox(width: 8),
          _accountButton(colors),
        ],
      ),
    );
  }

  /// Account icon (issue #42 — was a plain `Container`, non-interactive by
  /// construction). Until a dedicated account/profile screen exists, routes
  /// to the same Settings destination as `_contextMenuButton`'s "Settings"
  /// entry, via `_openSettings()` (which prefers `widget.onOpenSettings` —
  /// see `RootShellPage._openSettingsTab` — falling back to pushing
  /// `SettingsPage` directly).
  Widget _accountButton(FmColorScheme colors) {
    return SizedBox(
      width: 48,
      height: 48,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _openSettings,
          child: Tooltip(
            message: 'Account',
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
                child: Icon(Icons.person, size: 18, color: colors.onPrimary),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A quiet "you're offline" glyph beside the title (spec 012 follow-up). The only surviving
  /// signal that an Alexa-status refresh can't reach the server — the drawer no longer nags with
  /// a "couldn't refresh" row; it just shows the last-known state.
  Widget _offlineIndicator(FmColorScheme colors) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.services.connectivityService.isOffline,
      builder: (BuildContext context, bool offline, Widget? child) {
        if (!offline) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Tooltip(
            message: 'No network connection',
            child:
                Icon(Icons.cloud_off, size: 18, color: colors.onSurfaceVariant, semanticLabel: 'No network connection'),
          ),
        );
      },
    );
  }

  Widget _contextMenuButton(FmColorScheme colors) {
    // 48dp square (bug #12, 2026-09-26 QA pass — was 36x40, under
    // Android's 48dp minimum tap target).
    return SizedBox(
      width: 48,
      height: 48,
      child: PopupMenuButton<String>(
        padding: EdgeInsets.zero,
        icon: Icon(Icons.more_vert, color: colors.onSurfaceVariant),
        tooltip: 'Context menu',
        color: colors.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        constraints: const BoxConstraints(minWidth: 200),
        onSelected: (String value) {
          if (value == 'settings') {
            _openSettings();
          }
        },
        itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
          PopupMenuItem<String>(
            value: 'settings',
            height: 40,
            padding: context.fmDense(const EdgeInsets.symmetric(horizontal: 16, vertical: 8)),
            child: Text(
              'Settings',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: colors.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _undoBar(FmColorScheme colors) {
    if (_pendingUndoList == null) {
      return const SizedBox.shrink();
    }
    return GestureDetector(
      onTap: _undoDelete,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: context.fmDense(const EdgeInsets.fromLTRB(16, 0, 16, 8)),
        decoration: BoxDecoration(color: colors.primary, borderRadius: BorderRadius.circular(FmRadius.card)),
        padding: context.fmDense(const EdgeInsets.symmetric(horizontal: 16, vertical: 13)),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '"${_pendingUndoList!.name}" deleted',
                style: TextStyle(color: colors.onPrimary, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            Text(
              'UNDO',
              style: TextStyle(color: colors.onPrimary, fontWeight: FontWeight.bold, letterSpacing: 0.5, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(FmColorScheme colors) {
    if (_isLoading) {
      return Center(child: CircularProgressIndicator(color: colors.primary));
    }
    // The quick-create card (and, once there's something to filter, the
    // filter pills) stay available even with zero lists — FR-007, list
    // creation must never be blocked by there being nothing to show yet.
    if (_lists.isEmpty) {
      return CustomScrollView(
        slivers: <Widget>[
          SliverToBoxAdapter(child: _quickCreateCard(colors)),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: context.fmDense(const EdgeInsets.fromLTRB(32, 0, 32, 40)),
                child: RichText(
                  textAlign: TextAlign.center,
                  text: TextSpan(
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: colors.onSurface),
                    children: <InlineSpan>[
                      const TextSpan(text: 'No lists yet'),
                      TextSpan(text: '.', style: TextStyle(color: colors.primary)),
                      TextSpan(
                        text: '\nStart one above to get going.',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.normal, color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    final List<ShoppingList> filtered = _filteredLists;
    // Reordering only applies to the unfiltered "All Lists" view — dragging
    // within a Personal/Shared subset has no well-defined meaning against
    // the single underlying `displayOrder` without inventing a whole
    // per-filter ordering concept this app's data model doesn't have.
    final bool reorderable = _filter == _ListsFilter.all;
    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(child: _filterChips(colors)),
        SliverToBoxAdapter(child: _quickCreateCard(colors)),
        SliverPadding(
          padding: context.fmDense(const EdgeInsets.fromLTRB(16, 0, 16, 24)),
          sliver: reorderable
              ? SliverReorderableList(
                  itemCount: filtered.length,
                  onReorder: _handleReorder,
                  onReorderStart: (int index) {
                    HapticFeedback.lightImpact();
                    setState(() => _draggingListId = filtered[index].id);
                  },
                  onReorderEnd: (_) {
                    // Light bookend to the pickup tick above — confirms the
                    // card landed without needing to watch it settle
                    // (MOTION-HAPTICS-SOUND-AUDIT.md §3/§1, kept lighter
                    // than the lightImpact() pickup tick).
                    HapticFeedback.selectionClick();
                    setState(() => _draggingListId = null);
                  },
                  itemBuilder: (BuildContext context, int index) => _listCard(
                    filtered[index],
                    index,
                    colors,
                    reorderable: true,
                    key: ValueKey<String>(filtered[index].id),
                  ),
                )
              : SliverList.builder(
                  itemCount: filtered.length,
                  itemBuilder: (BuildContext context, int index) => _listCard(
                    filtered[index],
                    index,
                    colors,
                    reorderable: false,
                    key: ValueKey<String>(filtered[index].id),
                  ),
                ),
        ),
      ],
    );
  }

  List<ShoppingList> get _filteredLists {
    switch (_filter) {
      case _ListsFilter.all:
        return _lists;
      case _ListsFilter.personal:
        return _lists.where((ShoppingList l) => l.householdId == null).toList();
      case _ListsFilter.shared:
        return _lists.where((ShoppingList l) => l.householdId != null).toList();
    }
  }

  Widget _filterChips(FmColorScheme colors) {
    final int personalCount = _lists.where((ShoppingList l) => l.householdId == null).length;
    final int sharedCount = _lists.where((ShoppingList l) => l.householdId != null).length;
    return Padding(
      padding: context.fmDense(const EdgeInsets.fromLTRB(16, 12, 16, 8)),
      child: SizedBox(
        // 48dp (bug #12, 2026-09-26 QA pass — was 36, under Android's 48dp
        // minimum tap target): FmChip's own tap area now grows to fill
        // this without stretching the visible pill.
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: <Widget>[
            FmChip(
              label: 'All Lists (${_lists.length})',
              selected: _filter == _ListsFilter.all,
              onTap: () => setState(() => _filter = _ListsFilter.all),
            ),
            const SizedBox(width: 8),
            FmChip(
              label: 'Personal ($personalCount)',
              selected: _filter == _ListsFilter.personal,
              onTap: () => setState(() => _filter = _ListsFilter.personal),
            ),
            const SizedBox(width: 8),
            FmChip(
              label: 'Shared ($sharedCount)',
              selected: _filter == _ListsFilter.shared,
              onTap: () => setState(() => _filter = _ListsFilter.shared),
            ),
          ],
        ),
      ),
    );
  }

  /// Stitch's own "Start a Fresh List" prompt card — list creation lives
  /// here instead of a bottom bar (the user's explicit choice, see this
  /// file's header). Subtitle copy avoids Stitch's literal "smart pantry
  /// restock, or recipe meal plan" — neither feature exists yet.
  Widget _quickCreateCard(FmColorScheme colors) {
    final bool canAdd = _addController.text.trim().isNotEmpty;
    return Padding(
      padding: context.fmDense(const EdgeInsets.fromLTRB(16, 0, 16, 12)),
      child: Container(
        key: widget.services.guidedTour.keyFor(TourTarget.addList),
        padding: context.fmDense(const EdgeInsets.all(12)),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(FmRadius.card),
          boxShadow: FmShadow.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: colors.primaryFixed, borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.add_shopping_cart, size: 22, color: colors.onPrimaryFixed),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        'Start a Fresh List',
                        style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface),
                      ),
                      Text(
                        'Give it a name to get started.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily, fontSize: 13, color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: context.fmSpace(10)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(FmRadius.card),
                boxShadow: FmShadow.card,
              ),
              child: Row(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.edit_note, size: 20, color: colors.primary),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _addController,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _commitAdd(),
                      textInputAction: TextInputAction.done,
                      style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 15, color: colors.onSurface),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        hintText: 'e.g. Supermarket, Market, Pharmacy',
                        hintStyle: TextStyle(color: colors.outline),
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: canAdd ? _commitAdd : null,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: canAdd ? colors.primary : colors.outlineVariant,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            'Create',
                            style: TextStyle(
                                fontFamily: FmTypography.bodyFontFamily,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: colors.onPrimary),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.add, size: 16, color: colors.onPrimary),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Just now" / "N mins/hours/days ago" — no third-party package, this
  /// only needs coarse buckets for a card subtitle.
  String _relativeTime(DateTime at) {
    final Duration diff = DateTime.now().difference(at);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min${diff.inMinutes == 1 ? '' : 's'} ago';
    if (diff.inHours < 24) return '${diff.inHours} hour${diff.inHours == 1 ? '' : 's'} ago';
    return '${diff.inDays} day${diff.inDays == 1 ? '' : 's'} ago';
  }

  Widget _listCard(ShoppingList list, int index, FmColorScheme colors, {required bool reorderable, required Key key}) {
    final bool dragging = _draggingListId == list.id;
    final bool owned = list.isOwnedByDevice(_deviceId);
    final bool shared = list.householdId != null;
    final int total = list.items.length;
    final int done = list.items.where((item) => item.isPurchased).length;
    final double pct = total == 0 ? 0 : done / total;
    final bool complete = total > 0 && done == total;

    final Widget card = Container(
      padding: context.fmDense(const EdgeInsets.all(14)),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(FmRadius.card),
        boxShadow: dragging ? FmShadow.rowLifted : FmShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              FmListBadge(
                  name: list.name, color: list.color, textColor: list.textColor, outlineColor: list.outlineColor),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      list.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: <Widget>[
                        Icon(Icons.schedule, size: 14, color: colors.tertiary),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            'Updated ${_relativeTime(list.updatedAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontFamily: FmTypography.bodyFontFamily, fontSize: 13, color: colors.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (shared)
                if (owned)
                  if (_hasOtherMembers(list)) _sharedBadge(list, colors) else const SizedBox.shrink()
                else
                  _ownerBadge(list, colors),
              if (reorderable)
                ReorderableDelayedDragStartListener(
                  index: index,
                  child: SizedBox(
                    width: 32,
                    height: 44,
                    child: Center(
                        child: Icon(Icons.drag_indicator, size: 18, color: dragging ? colors.primary : colors.outline)),
                  ),
                ),
            ],
          ),
          if (total > 0) ...<Widget>[
            SizedBox(height: context.fmSpace(10)),
            // Wraps onto a second line at large text sizes instead of overflowing (#154).
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(complete ? Icons.check_circle : Icons.shopping_basket, size: 15, color: colors.primary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '$done of $total items collected',
                          style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.primary),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${(pct * 100).round()}%',
                    style:
                        TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 12, color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(FmRadius.pill),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 6,
                backgroundColor: colors.surfaceContainer,
                valueColor: AlwaysStoppedAnimation<Color>(complete ? colors.secondary : colors.primaryContainer),
              ),
            ),
          ],
          SizedBox(height: context.fmSpace(10)),
          // Wraps onto a second line at large text sizes instead of overflowing (#154).
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                          color: colors.surfaceContainer, borderRadius: BorderRadius.circular(FmRadius.pill)),
                      child: Text(
                        total == 0 ? 'Empty' : '$total item${total == 1 ? '' : 's'}',
                        style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily, fontSize: 11, color: colors.onSurfaceVariant),
                      ),
                    ),
                    if (shared)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: colors.secondaryFixed.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(FmRadius.pill),
                        ),
                        child: Text(
                          'Shared',
                          style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily, fontSize: 11, color: colors.onSecondaryContainer),
                        ),
                      ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'View items',
                      style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.primary),
                    ),
                    Icon(Icons.chevron_right, size: 18, color: colors.primary),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Padding(
      key: key,
      padding: context.fmDense(const EdgeInsets.only(bottom: 10)),
      child: _SwipeTeaseRow(
        // `Material` explicitly, not just relying on the ambient `Scaffold`
        // — `SliverReorderableList` re-parents the dragged item into an
        // `Overlay` mid-drag, which sits outside this page's own `Material`
        // ancestor, so `InkWell` would otherwise throw "No Material widget
        // found" the moment a drag actually starts.
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(FmRadius.card),
            onTap: () => _open(list),
            // Hold still to open the list's actions (a ring grows from the finger). The drag grip
            // at the top right has its own long-press for reordering, so presses there never start it.
            child: FmHoldRadiate(
              borderRadius: BorderRadius.circular(FmRadius.card),
              vetoZone: (Size size) => reorderable ? Rect.fromLTWH(size.width - 60, 0, 60, 68) : Rect.zero,
              onTriggered: () => _openActions(list),
              child: index == 0 && widget.services.guidedTour.current.value?.target == TourTarget.firstList
                  ? KeyedSubtree(key: widget.services.guidedTour.keyFor(TourTarget.firstList), child: card)
                  : card,
            ),
          ),
        ),
      ),
    );
  }

  /// A list shared with this device by someone else (FR-031) — tapping it shows who is on the
  /// list, with the option to leave.
  Widget _ownerBadge(ShoppingList list, FmColorScheme colors) {
    return InkWell(
      key: Key('lists-home-joined-badge-${list.id}'),
      customBorder: const CircleBorder(),
      onTap: () => _openCollaborators(list),
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: colors.surfaceContainer),
        child: Icon(Icons.people, size: 14, color: colors.onSurfaceVariant),
      ),
    );
  }

  /// A list this device owns and has shared with others (FR-024) — tapping
  /// it opens the (owner-only) collaborators view.
  Widget _sharedBadge(ShoppingList list, FmColorScheme colors) {
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: () => _openCollaborators(list),
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: colors.surfaceContainer),
        child: Icon(Icons.people, size: 14, color: colors.onSurfaceVariant),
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
