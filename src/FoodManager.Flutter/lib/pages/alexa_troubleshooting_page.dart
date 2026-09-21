import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/alexa_connection_service.dart';
import '../services/analytics_service.dart';

/// Reached two ways: automatically when a connect attempt fails (FR-021), and from Settings →
/// "Connecting Alexa — help" whether connected or not (FR-022). Static, provider-specific copy,
/// plus an optional "Try again" action.
///
/// [connectionService] is only supplied on the failure path — Settings' standalone help link opens
/// this page with no service, so it renders informational content only. When supplied, "Try again"
/// re-runs [AlexaConnectionService.confirmLink]; if that succeeds this page pops itself so the
/// [AlexaConnectFlowPage] beneath (still mounted) reveals its success screen.
class AlexaTroubleshootingPage extends StatefulWidget {
  const AlexaTroubleshootingPage({this.connectionService, this.analytics, super.key});

  final AlexaConnectionService? connectionService;
  final AnalyticsService? analytics;

  static const List<(String, String)> _tips = <(String, String)>[
    (
      'Check the skill name',
      'In the Alexa app, search the Skills store for "Food Manager" and make sure it shows as '
          'Enabled.',
    ),
    (
      'Use the same Google account',
      'Enable the skill and sign in there with the same Google account you use in Food Manager — '
          'not a different one.',
    ),
    (
      'Check your region',
      'Alexa skill account linking is only supported in regions where the Food Manager skill is '
          'published.',
    ),
    (
      'Still stuck?',
      'Contact support and we will help you finish connecting.',
    ),
  ];

  @override
  State<AlexaTroubleshootingPage> createState() => _AlexaTroubleshootingPageState();
}

class _AlexaTroubleshootingPageState extends State<AlexaTroubleshootingPage> {
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    widget.connectionService?.flow.addListener(_onFlowChanged);
  }

  @override
  void dispose() {
    widget.connectionService?.flow.removeListener(_onFlowChanged);
    super.dispose();
  }

  void _onFlowChanged() {
    final ConnectFlowState? state = widget.connectionService?.flow.value.state;
    if (state == ConnectFlowState.succeeded && mounted) {
      Navigator.of(context).pop();
      return;
    }
    if (mounted) setState(() => _checking = state == ConnectFlowState.confirming);
  }

  Future<void> _tryAgain() => widget.connectionService!.confirmLink();

  @override
  Widget build(BuildContext context) {
    final AlexaConnectionService? service = widget.connectionService;
    // Local light theme: pushed onto the app-root Navigator (and from Settings' Alexa card), so it
    // sits outside any page's own `Theme` wrapper.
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
                  const FmSubPageHeader(title: 'Connecting Alexa — help'),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                      children: <Widget>[
                        for (final (String title, String body) in AlexaTroubleshootingPage._tips)
                          Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(FmRadius.cardOuter),
                              boxShadow: FmShadow.card,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(title,
                                    style:
                                        TextStyle(color: colors.onSurface, fontSize: 16, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 6),
                                Text(body,
                                    style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14, height: 1.45)),
                              ],
                            ),
                          ),
                        if (service != null)
                          ElevatedButton(
                            key: const Key('troubleshooting-try-again'),
                            onPressed: _checking ? null : () => _tryAgain(),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.primary,
                              foregroundColor: colors.onPrimary,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: _checking
                                ? SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary),
                                  )
                                : const Text('Try again', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
