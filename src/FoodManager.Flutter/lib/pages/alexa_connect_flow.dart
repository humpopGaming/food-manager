import 'package:flutter/material.dart';

import '../services/alexa_connection_service.dart';
import '../services/alexa_link_service.dart' show LaunchOutcome;
import '../services/analytics_service.dart';
import '../services/session_token_store.dart';
import '../theme.dart';
import 'alexa_fallback_wizard_page.dart';
import 'alexa_reconciliation_card.dart';
import 'alexa_troubleshooting_page.dart';

/// The guided connect journey (US1). Pages bind only — all linking logic *and every state
/// transition* live in [AlexaConnectionService] (constitution Principle II): this page never
/// assigns `flow.value`, it renders it and calls service methods. It maps the eight
/// [ConnectFlowState]s onto four screens: intro (`idle`), in-progress (`starting` /
/// `awaitingReturn` / `confirming`), success (`succeeded`), the reconciliation card
/// (`needsReconciliation`), and "didn't finish" (`failed` / `abandoned`). The didn't-finish state
/// leaves **nothing** connected or designated (FR-014).
class AlexaConnectFlowPage extends StatefulWidget {
  const AlexaConnectFlowPage({
    required this.connectionService,
    required this.analytics,
    this.entryPoint = ConnectEntryPoint.list,
    this.originatingListId,
    this.originatingListName,
    super.key,
  });

  final AlexaConnectionService connectionService;
  final AnalyticsService analytics;
  final ConnectEntryPoint entryPoint;
  final String? originatingListId;
  final String? originatingListName;

  @override
  State<AlexaConnectFlowPage> createState() => _AlexaConnectFlowPageState();
}

class _AlexaConnectFlowPageState extends State<AlexaConnectFlowPage> {
  @override
  void initState() {
    super.initState();
    widget.connectionService.connectFlowVisible = true;
  }

  @override
  void dispose() {
    widget.connectionService.connectFlowVisible = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      appBar: AppBar(title: const Text('Connect to Alexa')),
      body: ValueListenableBuilder<ConnectFlowStatus>(
        valueListenable: widget.connectionService.flow,
        builder: (BuildContext context, ConnectFlowStatus status, _) {
          return switch (status.state) {
            ConnectFlowState.succeeded => _success(),
            ConnectFlowState.starting ||
            ConnectFlowState.awaitingReturn ||
            ConnectFlowState.confirming =>
              _inProgress(),
            ConnectFlowState.failed || ConnectFlowState.abandoned => _didntFinish(),
            ConnectFlowState.needsReconciliation =>
              AlexaReconciliationCard(connectionService: widget.connectionService),
            ConnectFlowState.idle => _intro(),
          };
        },
      ),
    );
  }

  Widget _pad(List<Widget> children) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _intro() => _pad(<Widget>[
        const Text('Connect Food Manager to Alexa',
            style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        const Text(
          'You will be taken to the Alexa app to enable the skill and sign in with Google. '
          'When you come back, this list becomes your Alexa voice list.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('connect-flow-continue'),
          onPressed: _startConnect,
          child: const Text('Continue'),
        ),
      ]);

  Widget _inProgress() => _pad(<Widget>[
        const SizedBox(height: 40),
        const Center(child: CircularProgressIndicator()),
        const SizedBox(height: 24),
        Semantics(
          liveRegion: true,
          child: const Text('Finishing in the Alexa app…',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary)),
        ),
      ]);

  Widget _success() => _pad(<Widget>[
        const Icon(Icons.check_circle, color: AppColors.primary, size: 48),
        const SizedBox(height: 16),
        const Text('Connected', style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(
          widget.connectionService.lastDesignationSkipped == 'not_owner'
              ? "You're connected, but this list wasn't set as your Alexa voice list because you don't own it. "
                  'Choose a list you own in Settings.'
              : widget.connectionService.status.value?.designatedListName != null
                  ? 'Alexa is now using "${widget.connectionService.status.value!.designatedListName}".'
                  : "You're connected. Choose which list Alexa should use.",
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('connect-flow-done'),
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Done'),
        ),
      ]);

  Widget _didntFinish() => _pad(<Widget>[
        const Icon(Icons.info_outline, color: AppColors.textMuted, size: 44),
        const SizedBox(height: 16),
        const Text("You didn't finish connecting",
            style: TextStyle(color: AppColors.textPrimary, fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text(
          'Nothing was connected or changed. You can try again, or see some tips for connecting.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 24),
        FilledButton(key: const Key('connect-flow-retry'), onPressed: _startConnect, child: const Text('Try again')),
        const SizedBox(height: 8),
        TextButton(
          key: const Key('connect-flow-help'),
          onPressed: _openHelp,
          child: const Text('Get help connecting'),
        ),
      ]);

  Future<void> _startConnect() async {
    await widget.analytics.connectIntroContinued();
    // startConnect never throws and never dead-ends: any failure registering or launching the
    // attempt lands the service in `failed`, which this page already renders with Retry/Help.
    final LaunchOutcome outcome = await widget.connectionService.startConnect(
      entryPoint: widget.entryPoint,
      originatingListId: widget.originatingListId,
      originatingListName: widget.originatingListName,
    );
    if (outcome == LaunchOutcome.launched || !mounted) return;
    // The primary hand-off couldn't start (FR-017/FR-018) — enter the hidden fallback wizard,
    // never a dead end (SC-004).
    final Object? result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => AlexaFallbackWizardPage(
          connectionService: widget.connectionService,
          entryPoint: widget.entryPoint,
        ),
      ),
    );
    // Backed out of the fallback wizard without connecting. The service decides what that means —
    // `abandonFlow` is a no-op if a confirmation landed while the wizard was closing, so this can
    // never paint "didn't finish" over a success.
    if (result != true) await widget.connectionService.abandonFlow();
  }

  Future<void> _openHelp() => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const AlexaTroubleshootingPage()),
      );
}
