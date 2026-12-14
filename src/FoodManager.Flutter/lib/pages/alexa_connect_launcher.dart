import 'package:flutter/material.dart';

import '../models/shopping_list.dart';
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
/// without a designated voice list — Settings has no originating list (FR-009) — [onNeedsVoiceList]
/// is invoked so the caller can prompt. It is *not* invoked when designation was deliberately
/// skipped because the user doesn't own the originating list (FR-010); the service already
/// excludes that case.
///
/// With no originating list (Settings) and exactly one list on the device, that list is used as the
/// originating list, so it becomes the voice list with no question asked; with two or more the
/// caller still prompts.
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
  if (originatingListId == null) {
    final ShoppingList? only = await services.listRepository.onlyList();
    if (only != null) {
      originatingListId = only.id;
      originatingListName = only.name;
    }
  }
  if (!context.mounted) return;
  service.beginConnect(
    entryPoint: entryPoint,
    originatingListId: originatingListId,
    originatingListName: originatingListName,
  );
  await Navigator.of(context).push<Object?>(
    MaterialPageRoute<Object?>(
      settings: const RouteSettings(name: '/alexa/connect'),
      builder: (_) => AlexaConnectFlowPage(
        connectionService: service,
        analytics: services.analyticsService,
        authService: services.authService,
        isOffline: services.connectivityService.isOffline,
      ),
    ),
  );
  await service.refresh();
  if (service.needsVoiceListPrompt) await onNeedsVoiceList?.call();
}
