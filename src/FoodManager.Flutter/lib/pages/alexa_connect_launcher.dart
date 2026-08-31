import 'package:flutter/material.dart';

import '../services/alexa_connection_service.dart' show AlexaConnectionService;
import '../services/app_services.dart';
import '../services/session_token_store.dart' show ConnectEntryPoint;
import 'alexa_connect_flow.dart';

/// The one connect-launch sequence, shared by every entry point (a list drawer on Lists Home, a
/// list's own page, and Settings). All three had a copy of it, and the copies had already drifted
/// — one checked a page-local snapshot of the link status to decide whether to prompt for a voice
/// list while the others read the service.
///
/// The sequence is: tell the service a journey is starting (which resets any previous outcome),
/// show the guided flow page, then re-read the single source of truth. If the connect finished
/// without a designated voice list — Settings has no originating list (FR-009), and the fallback
/// wizard's by-identity confirmation never auto-designates — [onNeedsVoiceList] is invoked so the
/// caller can prompt. It is *not* invoked when designation was deliberately skipped because the
/// user doesn't own the originating list (FR-010); the service already excludes that case.
///
/// [onNeedsVoiceList] must do its own `mounted` check: it runs after two awaits.
Future<void> launchAlexaConnectFlow(
  BuildContext context, {
  required AppServices services,
  required ConnectEntryPoint entryPoint,
  String? originatingListId,
  String? originatingListName,
  Future<void> Function()? onNeedsVoiceList,
}) async {
  final AlexaConnectionService service = services.alexaConnectionService;
  service.beginConnect(
    entryPoint: entryPoint,
    originatingListId: originatingListId,
    originatingListName: originatingListName,
  );
  await Navigator.of(context).push<Object?>(
    MaterialPageRoute<Object?>(
      builder: (_) => AlexaConnectFlowPage(
        connectionService: service,
        analytics: services.analyticsService,
        entryPoint: entryPoint,
        originatingListId: originatingListId,
        originatingListName: originatingListName,
      ),
    ),
  );
  await service.refresh();
  if (service.needsVoiceListPrompt) await onNeedsVoiceList?.call();
}
