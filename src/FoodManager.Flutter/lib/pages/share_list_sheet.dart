import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../design/design.dart';
import '../services/invite_service.dart';

/// Bottom sheet shown from "Share list" — first collects a required
/// owner-assigned name for whoever will redeem the code (FR-029), then
/// generates a single-use invite (FR-001) and displays its 5-digit code (no
/// deep-link/URL, Clarifications Q3).
///
/// Presentation-layer swap (spec 008 FR-010): this function's rendering is
/// now `design/lists/share_list_sheet.dart`'s `FmShareListSheet` (composed
/// from the shared `FmBottomSheet` shell) instead of a bespoke widget, so
/// this app now hits the real prototype pixel spec rather than the old
/// "approximates a native-app pixel spec" fallback — Inter is bundled and
/// the exact anatomy (title+Done header, uppercase-tracked field labels,
/// hero-numeral code display, three fixed share-via options) is ported.
/// One blocker from the old comment remains only *partially* resolved:
/// JetBrains Mono Bold still isn't bundled (Regular only), so the code
/// display's requested `w700` is still a Skia-synthesized faux-bold, not a
/// real bold face — see `FmTypography.shareCodeDisplay`'s doc comment and
/// `specs/008-design-system-component-library/extractions/
/// ShareListSheet.md` Gaps §1. Every service call below (`generateInvite`,
/// the native share sheet for Text/WhatsApp, clipboard copy) is unchanged
/// from the pre-existing implementation (FR-010) — only the rendering and
/// the copy option's label ("Copy text", matching the prototype exactly,
/// was "Copy code" before — see the extraction spec §5) changed.
Future<void> showShareListSheet(
  BuildContext context, {
  required Future<InviteResult> Function(String inviteeLabel) generateInvite,
}) {
  return showFmBottomSheet<void>(
    context,
    builder: (BuildContext sheetContext) => FmShareListSheet(
      generateCode: (String name) async => (await generateInvite(name)).inviteCode,
      onShareText: (String label, String code) => _shareVia(sheetContext, label, code),
      onShareWhatsApp: (String label, String code) => _shareVia(sheetContext, label, code),
      onCopyCode: (String code) => unawaited(Clipboard.setData(ClipboardData(text: code))),
    ),
  );
}

void _shareVia(BuildContext context, String label, String code) {
  unawaited(SharePlus.instance.share(
    ShareParams(text: 'Join my Food Manager list — use code $code to join.'),
  ));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Code shared via $label')));
  }
}
