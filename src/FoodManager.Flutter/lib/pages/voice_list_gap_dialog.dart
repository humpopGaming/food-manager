import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/alexa_connection_service.dart' show friendlyAlexaError;
import '../services/analytics_service.dart' show AnalyticsEntryPoint;
import '../services/app_services.dart';
import '../services/voice_list_gap.dart';
import 'voice_list_picker.dart';

/// Blocking notice that Alexa's voice list is not on this phone (issue #93). It is shown over
/// whatever page the user is on and cannot be dismissed: until the user points Alexa at a list on
/// this phone, every item they ask Alexa to add goes somewhere the app can never show, which they
/// would otherwise blame the app for.
///
/// Pops itself (returns true) once Alexa has been pointed at a list on this phone. A failure —
/// including no connection — keeps the dialog and says why, so the user can try again.
class VoiceListGapDialog extends StatefulWidget {
  const VoiceListGapDialog({required this.services, required this.gap, super.key});

  final AppServices services;
  final VoiceListGap gap;

  @override
  State<VoiceListGapDialog> createState() => _VoiceListGapDialogState();
}

class _VoiceListGapDialogState extends State<VoiceListGapDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _choose() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final owned = await ownedListsForVoice(widget.services);
      if (!mounted) return;
      if (owned.isEmpty) {
        setState(() => _error = 'Create a list on this phone first, then choose it for Alexa.');
        return;
      }
      final chosen = await showVoiceListPicker(context, owned);
      if (chosen == null || !mounted) return;
      await widget.services.alexaConnectionService
          .designateVoiceList(chosen.id, from: AnalyticsEntryPoint.voiceListPrompt);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e, stack) {
      // Connectivity failures are filtered out by `report` itself.
      widget.services.errorReportingService.report(e, stack, 'voice_list_gap.designate');
      if (mounted) setState(() => _error = friendlyAlexaError(e, where: 'VoiceListGapDialog'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Brightness brightness = Theme.of(context).brightness;
    final FmColorScheme colors = FmColorScheme.resolve(brightness);
    return Theme(
      data: FmAppTheme.of(brightness),
      child: PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: colors.surfaceContainerLowest,
          title: Semantics(
            liveRegion: true,
            child: Text("Alexa's list isn't on this phone",
                style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w700)),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Alexa is adding to “${widget.gap.listName}”, but that list isn’t on this '
                  'phone, so anything you ask Alexa to add won’t show up here. Choose a list on this '
                  'phone for Alexa to use instead.',
                  key: const Key('voice-list-gap-message'),
                  style: TextStyle(color: colors.onSurface, height: 1.4),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(_error!,
                        key: const Key('voice-list-gap-error'), style: TextStyle(color: colors.red)),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: FilledButton(
                key: const Key('voice-list-gap-choose'),
                onPressed: _busy ? null : _choose,
                child: Text(_error == null ? 'Choose a list on this phone' : 'Try again'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Watches the single Alexa status and, whenever the account's voice list is not on this phone,
/// shows [VoiceListGapDialog] over the app's current page. At most one dialog is open at a time;
/// it re-checks whenever the status changes (app start, resume, sign-in, connect).
class VoiceListGapPrompter {
  VoiceListGapPrompter({required this.services, required this.navigatorKey});

  final AppServices services;
  final GlobalKey<NavigatorState> navigatorKey;

  bool _showing = false;
  bool _checking = false;
  bool _recheck = false;
  bool _disposed = false;

  void start() {
    services.alexaConnectionService.status.addListener(_onStatus);
    _onStatus();
  }

  void dispose() {
    _disposed = true;
    services.alexaConnectionService.status.removeListener(_onStatus);
  }

  void _onStatus() => unawaited(check());

  Future<void> check() async {
    if (_showing || _disposed) return;
    if (_checking) {
      _recheck = true;
      return;
    }
    _checking = true;
    try {
      do {
        _recheck = false;
        final VoiceListGap? gap = VoiceListGap.of(
          services.alexaConnectionService.status.value,
          await services.listRepository.getAllOrdered(),
        );
        final BuildContext? context = navigatorKey.currentContext;
        if (gap == null || context == null || !context.mounted || _disposed) continue;
        _showing = true;
        try {
          await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => VoiceListGapDialog(services: services, gap: gap),
          );
        } finally {
          _showing = false;
        }
      } while (_recheck && !_disposed);
    } catch (e, stack) {
      // Never let a failed local read stop the app; the next status change tries again.
      services.errorReportingService.report(e, stack, 'voice_list_gap.check');
    } finally {
      _checking = false;
    }
  }
}
