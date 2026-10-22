import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/alexa_connection_service.dart';
import '../services/analytics_service.dart';
import '../models/signed_in_account.dart';
import '../services/auth_service.dart';
import 'linked_sign_in_methods_page.dart';

/// Reached two ways: automatically when a connect attempt fails (FR-021), and from Settings →
/// "Connecting Alexa — help" whether connected or not (FR-022). Static, provider-specific copy,
/// plus an optional "Try again" action.
///
/// [connectionService] is only supplied on the failure path — Settings' standalone help link opens
/// this page with no service, so it renders informational content only. When supplied, "Try again"
/// re-runs [AlexaConnectionService.confirmLink]; if that succeeds this page pops itself so the
/// [AlexaConnectFlowPage] beneath (still mounted) reveals its success screen.
class AlexaTroubleshootingPage extends StatefulWidget {
  const AlexaTroubleshootingPage({this.connectionService, this.analytics, this.authService, super.key});

  final AlexaConnectionService? connectionService;
  final AnalyticsService? analytics;

  /// When given, the "different sign-in" hint offers an "Add a sign-in method" button.
  final AuthService? authService;

  // Not "Settings > Link Account": Alexa only offers that once it has been refused with the old
  // link, and shows "Linked" (not tappable) until then. Disabling and re-enabling always leads to
  // the sign-in page (checked on a Pixel 8 Pro, 2026-10-15).
  static const String _relinkSteps = 'tap Disable Skill, then Enable to Use';

  static const List<(String, String)> _tips = <(String, String)>[
    (
      'Check the skill name',
      'In the Alexa app, search the Skills store for "Food Manager" and make sure it shows as '
          'Enabled.',
    ),
    (
      'Skill already enabled?',
      'Open the Food Manager skill in the Alexa app (More > Skills & Games > Your Skills), $_relinkSteps, '
          'and sign in again.',
    ),
    (
      'Use the same sign-in method',
      'Enable the skill and sign in there with the same method you use in Food Manager (Amazon, '
          'Google, Microsoft or email) — not a different one.',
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

  /// Adds the sign-in method used in the Alexa app to this account, then re-reads the Alexa status
  /// (the account may now be the one Alexa is linked to) so "Try again" can succeed.
  Future<void> _addSignInMethod() => startAddSignInMethodFlow(
        context,
        widget.authService!,
        onChanged: () => unawaited(widget.connectionService?.refresh()),
      );

  /// A check that found no link while the user was signed in most likely means Alexa is linked
  /// under a different sign-in method than the one used here (spec 030).
  bool _showDifferentSignInHint(AlexaConnectionService? service) =>
      service != null &&
      service.flow.value.state == ConnectFlowState.failed &&
      service.flow.value.failureReason == ConnectFailureReason.notLinked;

  /// A check that found this account's link was removed here (Disconnect): Alexa still shows the
  /// skill as enabled, so the way back is disabling and re-enabling it there, not another sign-in.
  bool _showRelinkHint(AlexaConnectionService? service) =>
      service != null &&
      service.flow.value.state == ConnectFlowState.failed &&
      service.flow.value.failureReason == ConnectFailureReason.relinkInAlexa;

  /// The sign-in methods on this account, by name ("Amazon", "Amazon or Google"), for the re-link
  /// hint; a general phrase when they are not known.
  String _methodNames() {
    final List<String> names = <String>{
      for (final SignInMethodInfo m in widget.authService?.account.value?.methods ?? const <SignInMethodInfo>[])
        SignInProvider.displayName(m.provider),
    }.toList();
    return names.isEmpty ? 'the method you use in Food Manager' : names.join(' or ');
  }

  Widget _relinkHint(FmColorScheme colors) => Container(
        key: const Key('troubleshooting-relink-hint'),
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(FmRadius.cardOuter),
          border: Border.all(color: colors.primary, width: 1.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.info_outline, color: colors.primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              // Appears after a failed check, so announce it (WCAG 4.1.3).
              child: Semantics(
                liveRegion: true,
                child: Text(
                  'Alexa was disconnected from Food Manager, but the skill is still enabled in the Alexa app. '
                  'Open the Food Manager skill there (More > Skills & Games > Your Skills), '
                  '${AlexaTroubleshootingPage._relinkSteps}, and sign in with ${_methodNames()}. '
                  'Then tap Try again.',
                  style: TextStyle(color: colors.onSurface, fontSize: 14, height: 1.45, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      );

  /// A check that failed because the service itself failed (not because Alexa is unlinked) says so,
  /// rather than leaving the generic tips to imply the user did something wrong.
  bool _showServiceProblemHint(AlexaConnectionService? service) =>
      service != null &&
      service.flow.value.state == ConnectFlowState.failed &&
      service.flow.value.failureReason == ConnectFailureReason.server;

  Widget _serviceProblemHint(FmColorScheme colors) => Container(
        key: const Key('troubleshooting-service-problem-hint'),
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(FmRadius.cardOuter),
          border: Border.all(color: colors.primary, width: 1.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.info_outline, color: colors.primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              // Appears after a failed check, so announce it (WCAG 4.1.3).
              child: Semantics(
                liveRegion: true,
                child: Text(
                  'Food Manager had a problem checking your connection. This is not caused by anything you '
                  'did — try again in a moment.',
                  style: TextStyle(color: colors.onSurface, fontSize: 14, height: 1.45, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _differentSignInHint(FmColorScheme colors) => Container(
        key: const Key('troubleshooting-different-sign-in-hint'),
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(FmRadius.cardOuter),
          border: Border.all(color: colors.primary, width: 1.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.info_outline, color: colors.primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  // Appears after a failed check, so announce it (WCAG 4.1.3).
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      'Alexa may be linked to a different sign-in. Sign in to Food Manager with the method you '
                      'used in the Alexa app, or add it in Settings > Linked sign-in methods.',
                      style:
                          TextStyle(color: colors.onSurface, fontSize: 14, height: 1.45, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (widget.authService != null)
                    TextButton(
                      key: const Key('troubleshooting-add-sign-in-method'),
                      onPressed: _addSignInMethod,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(64, 48),
                        padding: EdgeInsets.zero,
                        foregroundColor: colors.primary,
                        alignment: Alignment.centerLeft,
                      ),
                      child: const Text('Add a sign-in method', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
            ),
          ],
        ),
      );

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
                        if (_showRelinkHint(service)) _relinkHint(colors),
                        if (_showDifferentSignInHint(service)) _differentSignInHint(colors),
                        if (_showServiceProblemHint(service)) _serviceProblemHint(colors),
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
