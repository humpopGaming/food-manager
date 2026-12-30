import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../services/alexa_connection_service.dart';
import '../services/alexa_diagnosis.dart';
import '../services/analytics_service.dart';
import '../services/link_recheck_session.dart';
import '../models/signed_in_account.dart';
import '../services/auth_service.dart';
import 'linked_sign_in_methods_page.dart';

/// Reached two ways: automatically when a connect attempt fails (FR-021), and from Settings →
/// "Connecting Alexa — help" whether connected or not (FR-022). Shows one diagnosis card for the
/// reason the last check failed (spec 031) — what is wrong, numbered steps, one primary action —
/// with the general tips folded away under "Still stuck?".
///
/// [connectionService] is only supplied on the failure path — Settings' standalone help link opens
/// this page with no service, so it renders the general "How connecting works" card only. When
/// supplied, "Check again" re-runs [AlexaConnectionService.confirmLink]; if that succeeds this page
/// pops itself so the [AlexaConnectFlowPage] beneath (still mounted) reveals its success screen.
class AlexaTroubleshootingPage extends StatefulWidget {
  const AlexaTroubleshootingPage({
    this.connectionService,
    this.analytics,
    this.authService,
    this.isOffline,
    this.diagnosticsCode,
    super.key,
  });

  /// Builds the copyable diagnostics code from the two-letter reason; defaults to the running
  /// build ([DiagnosticsCode.forCurrentBuild]). A seam for tests.
  final Future<String> Function(String letter)? diagnosticsCode;

  final AlexaConnectionService? connectionService;
  final AnalyticsService? analytics;

  /// When given, the not-linked card offers an "Add a sign-in method" button.
  final AuthService? authService;

  /// Whether the device has no connection; while true a failed check shows the no-connection card.
  final ValueListenable<bool>? isOffline;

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
      'Contact support',
      'Contact support and we will help you finish connecting.',
    ),
  ];

  @override
  State<AlexaTroubleshootingPage> createState() => _AlexaTroubleshootingPageState();
}

class _AlexaTroubleshootingPageState extends State<AlexaTroubleshootingPage> with WidgetsBindingObserver {
  bool _checking = false;
  bool _stuckOpen = false;

  /// The diagnostics code shown in "Still stuck?", and the outcome of the last copy attempt.
  String? _code;
  String? _copyMessage;

  /// The reason of the last failed check. Kept while a new check runs so the card does not flip to
  /// the general one for the moment the flow is `confirming`.
  ConnectFailureReason? _reason;

  /// Quietly re-checks the link while the user finishes in the Alexa app (spec 031). Only for a
  /// page opened after a failed check; the standalone help page has nothing to wait for.
  LinkRecheckSession? _recheck;

  @override
  void initState() {
    super.initState();
    final AlexaConnectionService? service = widget.connectionService;
    final ConnectFlowStatus? flow = service?.flow.value;
    if (flow != null && flow.state == ConnectFlowState.failed) _reason = flow.failureReason;
    _checking = flow?.state == ConnectFlowState.confirming;
    service?.flow.addListener(_onFlowChanged);
    if (service != null && flow?.state == ConnectFlowState.failed) {
      _recheck = LinkRecheckSession(
        check: service.recheckQuietly,
        isOffline: widget.isOffline ?? const _NeverOffline(),
      )..start();
      WidgetsBinding.instance.addObserver(this);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recheck?.dispose();
    widget.connectionService?.flow.removeListener(_onFlowChanged);
    super.dispose();
  }

  /// Coming back from the Alexa app is when the link most likely just appeared: check at once.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _recheck?.resume();
  }

  void _onFlowChanged() {
    final ConnectFlowStatus? flow = widget.connectionService?.flow.value;
    if (flow == null || !mounted) return;
    if (flow.state == ConnectFlowState.succeeded) {
      _recheck?.stop();
      // The page vanishes on its own, so say what happened (WCAG 4.1.3).
      unawaited(SemanticsService.sendAnnouncement(View.of(context), 'Connected', Directionality.of(context)));
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _checking = flow.state == ConnectFlowState.confirming;
      if (flow.state == ConnectFlowState.failed) _reason = flow.failureReason;
    });
  }

  Future<void> _checkAgain() => widget.connectionService!.confirmLink();

  /// The code for the card on screen now, with the time it is asked for.
  Future<String> _buildCode() {
    final bool offline = (widget.isOffline ?? const _NeverOffline()).value;
    final String letter = AlexaDiagnosis.forReason(_reason, isOffline: offline).codeLetter;
    return (widget.diagnosticsCode ?? DiagnosticsCode.forCurrentBuild)(letter);
  }

  Future<void> _toggleStillStuck() async {
    setState(() => _stuckOpen = !_stuckOpen);
    if (!_stuckOpen) return;
    final String code = await _buildCode();
    if (mounted) setState(() => _code = code);
  }

  /// Copies a fresh code (so it names the card showing now, and the time of the copy). A clipboard
  /// that refuses is told to the user; the code stays on screen to read out.
  Future<void> _copyCode() async {
    final String code = await _buildCode();
    String message = 'Code copied';
    try {
      await Clipboard.setData(ClipboardData(text: code));
    } catch (_) {
      message = "Couldn't copy";
    }
    if (!mounted) return;
    setState(() {
      _code = code;
      _copyMessage = message;
    });
  }

  /// Adds the sign-in method used in the Alexa app to this account, then re-reads the Alexa status
  /// (the account may now be the one Alexa is linked to) so "Check again" can succeed.
  Future<void> _addSignInMethod() => startAddSignInMethodFlow(
        context,
        widget.authService!,
        onChanged: () => unawaited(widget.connectionService?.refresh()),
      );

  /// The sign-in methods on this account, by name ("Amazon", "Google"); empty when not known.
  List<String> _methodNames() => <String>{
        for (final SignInMethodInfo m in widget.authService?.account.value?.methods ?? const <SignInMethodInfo>[])
          SignInProvider.displayName(m.provider),
      }.toList();

  Widget _card(FmColorScheme colors, AlexaDiagnosis d) {
    final bool failure = d.kind != AlexaDiagnosisKind.howItWorks;
    final bool canCheck = widget.connectionService != null && d.primaryAction == AlexaDiagnosisAction.checkAgain;
    final bool canAdd = widget.authService != null && d.secondaryAction == AlexaDiagnosisAction.addSignInMethod;
    return Container(
      key: Key('diagnosis-card-${d.kind.name}'),
      margin: context.fmDense(const EdgeInsets.only(bottom: 14)),
      padding: context.fmDense(const EdgeInsets.all(16)),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(FmRadius.cardOuter),
        border: failure ? Border.all(color: colors.primary, width: 1.5) : null,
        boxShadow: failure ? null : FmShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // Appears after a failed check, so announce it (WCAG 4.1.3).
          Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(d.headline, style: TextStyle(color: colors.onSurface, fontSize: 18, fontWeight: FontWeight.w700)),
                if (d.note != null) ...<Widget>[
                  SizedBox(height: context.fmSpace(8)),
                  Text(d.note!, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14, height: 1.45)),
                ],
                for (int i = 0; i < d.steps.length; i++)
                  Padding(
                    padding: context.fmDense(const EdgeInsets.only(top: 10)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: 24,
                          child: Text('${i + 1}.',
                              style: TextStyle(color: colors.primary, fontSize: 14, fontWeight: FontWeight.w700)),
                        ),
                        Expanded(
                          child: Text(d.steps[i],
                              style: TextStyle(color: colors.onSurface, fontSize: 14, height: 1.45)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (canCheck) ...<Widget>[
            SizedBox(height: context.fmSpace(16)),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const Key('troubleshooting-try-again'),
                onPressed: _checking ? null : () => unawaited(_checkAgain()),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  padding: context.fmDense(const EdgeInsets.symmetric(vertical: 14)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _checking
                    ? SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary),
                      )
                    : const Text('Check again', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
          if (canAdd)
            TextButton(
              key: const Key('troubleshooting-add-sign-in-method'),
              onPressed: _addSignInMethod,
              style: TextButton.styleFrom(
                minimumSize: const Size(64, 48),
                padding: EdgeInsets.zero,
                foregroundColor: colors.primary,
                alignment: Alignment.centerLeft,
              ),
              child: const Text('Signed in to Alexa another way? Add that sign-in method',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  Widget _stillStuck(FmColorScheme colors) => Container(
        key: const Key('troubleshooting-still-stuck'),
        margin: context.fmDense(const EdgeInsets.only(bottom: 14)),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(FmRadius.cardOuter),
          boxShadow: FmShadow.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              button: true,
              expanded: _stuckOpen,
              child: InkWell(
                key: const Key('troubleshooting-still-stuck-toggle'),
                borderRadius: BorderRadius.circular(FmRadius.cardOuter),
                onTap: () => unawaited(_toggleStillStuck()),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text('Still stuck?',
                              style: TextStyle(color: colors.onSurface, fontSize: 16, fontWeight: FontWeight.w700)),
                        ),
                        Icon(_stuckOpen ? Icons.expand_less : Icons.expand_more, color: colors.onSurfaceVariant),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_stuckOpen)
              Padding(
                padding: context.fmDense(const EdgeInsets.fromLTRB(16, 0, 16, 16)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Send this code to support so we can see what happened:',
                        style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14, height: 1.45)),
                    if (_code != null)
                      Padding(
                        padding: context.fmDense(const EdgeInsets.only(top: 6)),
                        child: SelectableText(_code!,
                            style: TextStyle(color: colors.onSurface, fontSize: 14, fontWeight: FontWeight.w700)),
                      ),
                    TextButton.icon(
                      key: const Key('troubleshooting-copy-code'),
                      onPressed: () => unawaited(_copyCode()),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(64, 48),
                        padding: EdgeInsets.zero,
                        foregroundColor: colors.primary,
                        alignment: Alignment.centerLeft,
                      ),
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy code', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    if (_copyMessage != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(_copyMessage!,
                            style: TextStyle(color: colors.onSurface, fontSize: 14, fontWeight: FontWeight.w600)),
                      ),
                    for (final (String title, String body) in AlexaTroubleshootingPage._tips) ...<Widget>[
                      SizedBox(height: context.fmSpace(14)),
                      Text(title,
                          style: TextStyle(color: colors.onSurface, fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(body, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14, height: 1.45)),
                    ],
                  ],
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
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
                    child: ValueListenableBuilder<bool>(
                      valueListenable: widget.isOffline ?? const _NeverOffline(),
                      builder: (BuildContext context, bool offline, Widget? _) {
                        final AlexaDiagnosis diagnosis =
                            AlexaDiagnosis.forReason(_reason, methodNames: _methodNames(), isOffline: offline);
                        return ListView(
                          padding: context.fmDense(const EdgeInsets.fromLTRB(16, 16, 16, 28)),
                          children: <Widget>[
                            _card(colors, diagnosis),
                            _stillStuck(colors),
                          ],
                        );
                      },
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

/// Stands in when no connectivity source is supplied (Settings' standalone link, tests).
class _NeverOffline extends ValueListenable<bool> {
  const _NeverOffline();
  @override
  bool get value => false;
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}
