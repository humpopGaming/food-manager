import 'package:flutter/material.dart';

import '../services/alexa_connection_service.dart';
import '../services/analytics_service.dart';
import '../theme.dart';
import 'alexa_troubleshooting_page.dart';

/// The guided connect journey (US1). Pages bind only — all linking logic and every state
/// transition live in [AlexaConnectionService] (constitution Principle II): this page renders
/// `flow` and calls service methods, it never assigns `flow.value`.
///
/// There is no in-app launch of Alexa: the user enables the "Food Manager" skill themselves in the
/// Alexa app, then taps the check-connection action here. It maps the [ConnectFlowState]s onto
/// three screens: instructions (`idle`), working (`confirming`), and success (`succeeded`). Reaching
/// `failed` isn't rendered inline — it pushes [AlexaTroubleshootingPage], which offers its own retry.
class AlexaConnectFlowPage extends StatefulWidget {
  const AlexaConnectFlowPage({
    required this.connectionService,
    required this.analytics,
    super.key,
  });

  final AlexaConnectionService connectionService;
  final AnalyticsService analytics;

  @override
  State<AlexaConnectFlowPage> createState() => _AlexaConnectFlowPageState();
}

class _AlexaConnectFlowPageState extends State<AlexaConnectFlowPage> {
  bool _troubleshootingShown = false;

  @override
  void initState() {
    super.initState();
    widget.connectionService.flow.addListener(_onFlowChanged);
  }

  @override
  void dispose() {
    widget.connectionService.flow.removeListener(_onFlowChanged);
    super.dispose();
  }

  /// Pushes the troubleshooting page at most once per page instance: a retry from that page calls
  /// [AlexaConnectionService.confirmLink] on this same service, which cycles back through
  /// `confirming`/`failed` while the troubleshooting page is already on top — this listener is
  /// still attached (the page is merely covered, not disposed) and must not push a second copy.
  void _onFlowChanged() {
    final ConnectFlowState state = widget.connectionService.flow.value.state;
    if (state == ConnectFlowState.failed && !_troubleshootingShown) {
      _troubleshootingShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => AlexaTroubleshootingPage(
              connectionService: widget.connectionService,
              analytics: widget.analytics,
            ),
          ),
        );
      });
    }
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
            // `failed` renders the same instructions as `idle`: the troubleshooting page is pushed
            // on top a moment later (see _onFlowChanged), but if the user backs out of it without
            // succeeding, this page must still show something to retry from — not a blank screen.
            ConnectFlowState.idle || ConnectFlowState.failed => _instructions(),
            ConnectFlowState.confirming => _working('Checking your connection…'),
            ConnectFlowState.succeeded => _success(context),
          };
        },
      ),
    );
  }

  Widget _pad(List<Widget> children) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _instructions() => _pad(<Widget>[
        const Text('Connect Food Manager to Alexa',
            style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        const Text(
          'In the Alexa app, search Skills for "Food Manager", enable it, and sign in with the '
          "same Google account you use here. Once you've enabled the skill, tap below to check "
          'the connection.'
          '\n\n'
          'When it works, this list becomes your Alexa voice list.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('connect-flow-confirm'),
          onPressed: () => widget.connectionService.confirmLink(),
          child: const Text('Check connection'),
        ),
      ]);

  Widget _working(String label) => _pad(<Widget>[
        const SizedBox(height: 40),
        const Center(child: CircularProgressIndicator()),
        const SizedBox(height: 24),
        Semantics(
          liveRegion: true,
          child: Text(label, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary)),
        ),
      ]);

  Widget _success(BuildContext context) => _pad(<Widget>[
        const Icon(Icons.check_circle, color: AppColors.primary, size: 48),
        const SizedBox(height: 16),
        const Text('Connected', style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(
          widget.connectionService.lastDesignationSkipped == 'not_owner'
              ? "You're connected, but this list wasn't set as your Alexa voice list because you "
                  "don't own it. Choose a list you own in Settings."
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
}
