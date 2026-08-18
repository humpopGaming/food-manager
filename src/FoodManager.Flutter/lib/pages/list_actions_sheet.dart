import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/invite_service.dart';
import '../services/list_repository.dart' show DuplicateListMode;
import 'share_list_sheet.dart';

/// Double-tap actions sheet for one list on Lists Home (FR-015): rename (any
/// member, Acceptance Scenarios 1-2), duplicate (any member — duplication
/// never touches ownership, FR-019), and share/delete — the latter two
/// owner-only (FR-020/FR-035; a list with no owner distinction, i.e. never
/// shared, always counts as owned). `leave` is accepted but optional — no
/// caller supplies it yet (no backend operation exists for it), so the row
/// stays hidden until a future story wires one in.
///
/// Delete shows a confirmation dialog (FR-018) before calling [delete] —
/// the caller (Lists Home) owns the undo-toast state afterward, mirroring
/// how item deletion's undo already works on `ShoppingListPage`. Leave, if
/// wired, mirrors the same confirm-then-call pattern.
///
/// Presentation-layer swap (spec 008 FR-010): this function's rendering is
/// now `design/lists/list_actions_sheet.dart`'s `FmListActionsSheet`
/// (composed from the shared `FmBottomSheet` shell) instead of a bespoke
/// widget — every service call below (`rename`/`generateInvite`/`delete`/
/// `duplicate`/`designateVoiceList`/`unlinkVoiceList`) is unchanged. The one
/// real behavior change is duplication itself: it now happens from within
/// the sheet's nested sub-panel (calling [duplicate] directly) rather than
/// via a second, separate `DuplicateListSheet` route — see
/// `specs/008-design-system-component-library/extractions/
/// ListActionsSheet.md` §8/gap #2.
Future<void> showListActionsSheet(
  BuildContext context, {
  required String currentName,
  required bool isOwner,
  required Future<void> Function(String name) rename,
  required Future<InviteResult> Function(String inviteeLabel) generateInvite,
  required Future<void> Function() delete,
  required Future<void> Function(DuplicateListMode mode) duplicate,
  bool isSignedIn = false,
  bool isDesignatedVoiceList = false,
  Future<void> Function()? designateVoiceList,
  Future<void> Function()? unlinkVoiceList,
  Future<void> Function()? leave,
}) async {
  String? pendingAction;

  await showFmBottomSheet<void>(
    context,
    builder: (_) => FmListActionsSheet(
      currentName: currentName,
      isOwner: isOwner,
      onRename: rename,
      onDuplicate: (FmDuplicateListOption option) => duplicate(_toDuplicateListMode(option)),
      onShare: isOwner ? () => pendingAction = 'share' : null,
      onDelete: isOwner ? () => pendingAction = 'delete' : null,
      onLeave: (!isOwner && leave != null) ? () => pendingAction = 'leave' : null,
      voiceAssistanceLabel: (isOwner && isSignedIn)
          ? (isDesignatedVoiceList ? 'Unlink Alexa voice list' : 'Set as Alexa voice list')
          : null,
      onVoiceAssistance: (isOwner && isSignedIn)
          ? () => pendingAction = isDesignatedVoiceList ? 'unlinkVoiceList' : 'designateVoiceList'
          : null,
    ),
  );
  if (!context.mounted) {
    return;
  }

  if (pendingAction == 'share') {
    await showShareListSheet(context, generateInvite: generateInvite);
  } else if (pendingAction == 'designateVoiceList') {
    await designateVoiceList?.call();
  } else if (pendingAction == 'unlinkVoiceList') {
    await unlinkVoiceList?.call();
  } else if (pendingAction == 'delete') {
    final bool confirmed = await showFmConfirmDialog(
      context,
      title: 'Are you sure?',
      body: 'This list and its items will be deleted.',
      confirmLabel: 'Delete',
    );
    if (confirmed) {
      await delete();
    }
  } else if (pendingAction == 'leave') {
    final bool confirmed = await showFmConfirmDialog(
      context,
      title: 'Are you sure?',
      body: "You'll lose access to this shared list.",
      confirmLabel: 'Leave',
    );
    if (confirmed) {
      await leave?.call();
    }
  }
}

DuplicateListMode _toDuplicateListMode(FmDuplicateListOption option) {
  switch (option) {
    case FmDuplicateListOption.whole:
      return DuplicateListMode.whole;
    case FmDuplicateListOption.unpurchased:
      return DuplicateListMode.unpurchased;
    case FmDuplicateListOption.purchased:
      return DuplicateListMode.purchased;
    case FmDuplicateListOption.empty:
      return DuplicateListMode.empty;
  }
}
