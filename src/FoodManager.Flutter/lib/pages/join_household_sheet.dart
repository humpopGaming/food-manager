import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/invite_service.dart';

/// Bottom sheet shown from "Join via code" — enters a 5-digit invite code
/// and redeems it, adding the shared list as a new, additional entry on
/// Lists Home alongside whatever lists already exist (research.md §6 —
/// redemption is additive, not a destructive replace, now that sharing is
/// per-list), and shows a distinct message per failure reason (Acceptance
/// Scenario 2.4).
///
/// Rendering is delegated to the design-system `FmJoinSharedListSheet`
/// (spec 008, `specs/008-design-system-component-library/extractions/
/// JoinSharedListSheet.md`) via the shared `showFmBottomSheet` presenter —
/// this file now only wires the existing `redeemInvite` service call and
/// the [RedeemException] failure-reason messages into that component's
/// caller-owned `onSubmit`/`errorMessage` contract (FR-010: only this
/// page's rendering changes, `InviteService` itself is untouched).
Future<void> showJoinHouseholdSheet(
  BuildContext context, {
  required Future<RedeemResult> Function(String code) redeemInvite,
}) {
  return showFmBottomSheet<void>(
    context,
    builder: (_) => FmJoinSharedListSheet(
      onSubmit: (String code) async {
        await redeemInvite(code);
      },
      errorMessage: (Object error) {
        if (error is RedeemException) {
          return _messageFor(error.reason);
        }
        return 'Could not join. Check your connection and try again.';
      },
    ),
  );
}

String _messageFor(RedeemFailureReason reason) {
  switch (reason) {
    case RedeemFailureReason.alreadyRedeemed:
      return 'That code has already been used.';
    case RedeemFailureReason.expired:
      return 'That code has expired.';
    case RedeemFailureReason.notFound:
      return "We couldn't find that code. Check it and try again.";
  }
}
