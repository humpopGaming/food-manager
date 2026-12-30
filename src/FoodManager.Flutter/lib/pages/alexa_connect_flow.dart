import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../services/alexa_connection_service.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import 'alexa_troubleshooting_page.dart';
import 'sign_in_page.dart';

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
    this.authService,
    this.isOffline,
    super.key,
  });

  final AlexaConnectionService connectionService;
  final AnalyticsService analytics;

  /// Passed on to the help page so a failed check shows the no-connection card while offline.
  final ValueListenable<bool>? isOffline;

  /// When given, "Check connection" first asks a signed-out user to sign in (any method), because
  /// the connection is checked by account. Null keeps the check unconditional (tests/legacy).
  final AuthService? authService;

  @override
  State<AlexaConnectFlowPage> createState() => _AlexaConnectFlowPageState();
}

class _AlexaConnectFlowPageState extends State<AlexaConnectFlowPage> {
  bool _troubleshootingShown = false;

  /// Guards the one-time success haptic below against firing again if the
  /// listener fires more than once while already `succeeded` (this flow
  /// has no path back out of `succeeded` today, but the guard costs
  /// nothing and keeps the reserved-strong haptic tier from repeating).
  bool _successHapticFired = false;

  @override
  void initState() {
    super.initState();
    widget.connectionService.flow.addListener(_onFlowChanged);
  }

  /// The check-connection action. The connection is checked by account, so a signed-out user is
  /// taken to sign in first (with whichever method they use in the Alexa app); backing out of that
  /// leaves this page as it was and checks nothing.
  Future<void> _confirm() async {
    final AuthService? auth = widget.authService;
    if (auth != null && !await widget.connectionService.hasCredential()) {
      if (!mounted) return;
      final bool? signedIn = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          settings: const RouteSettings(name: '/alexa/connect/sign-in'),
          builder: (_) => SignInPage(authService: auth),
        ),
      );
      if (signedIn != true || !mounted) return;
    }
    await widget.connectionService.confirmLink();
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
    if (state == ConnectFlowState.succeeded && !_successHapticFired) {
      // The one reserved-strong haptic in the app (MOTION-HAPTICS-SOUND-
      // AUDIT.md §7) — a rare, high-stakes success the user has actively
      // been waiting for, sometimes after retrying. Deliberately
      // `heavyImpact()`, distinct from the `mediumImpact()` used for
      // every delete confirmation elsewhere: the audit's own vocabulary
      // section names this tier "reserved-strong" and says it must not
      // feel like anything else in the app, which `mediumImpact()` alone
      // wouldn't deliver since that's already spent on delete.
      _successHapticFired = true;
      HapticFeedback.heavyImpact();
    }
    if (state == ConnectFlowState.failed && !_troubleshootingShown) {
      _troubleshootingShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/alexa/troubleshooting'),
            builder: (_) => AlexaTroubleshootingPage(
              connectionService: widget.connectionService,
              analytics: widget.analytics,
              authService: widget.authService,
              isOffline: widget.isOffline,
            ),
          ),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Local light theme: this route is pushed onto the app-root Navigator, outside any page's own
    // `Theme` wrapper, so without it `context.fmColors` would fall back to the dark scheme.
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) => Scaffold(
          backgroundColor: context.fmColors.canvas,
          body: SafeArea(
            child: Column(
              children: <Widget>[
                const FmSubPageHeader(title: 'Connect to Alexa'),
                Expanded(
                  child: SingleChildScrollView(
                    padding: context.fmDense(const EdgeInsets.fromLTRB(16, 16, 16, 28)),
                    child: ValueListenableBuilder<ConnectFlowStatus>(
                      valueListenable: widget.connectionService.flow,
                      builder: (BuildContext context, ConnectFlowStatus status, _) {
                        final FmColorScheme colors = context.fmColors;
                        return switch (status.state) {
                          // `failed` renders the same instructions as `idle`: the troubleshooting page is
                          // pushed on top a moment later (see _onFlowChanged), but if the user backs out
                          // of it without succeeding, this page must still show something to retry from.
                          ConnectFlowState.idle || ConnectFlowState.failed => _instructions(colors),
                          ConnectFlowState.confirming => _working(colors, 'Checking your connection…'),
                          ConnectFlowState.succeeded => _success(context, colors),
                        };
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(FmColorScheme colors, List<Widget> children) => Container(
        padding: context.fmDense(const EdgeInsets.all(20)),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(FmRadius.cardOuter),
          boxShadow: FmShadow.card,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _primaryButton(FmColorScheme colors,
          {required Key key, required VoidCallback onPressed, required String label}) =>
      ElevatedButton(
        key: key,
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          padding: context.fmDense(const EdgeInsets.symmetric(vertical: 14)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      );

  Widget _instructions(FmColorScheme colors) => _card(colors, <Widget>[
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: colors.tertiaryFixed, borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.mic_none, size: 24, color: colors.onTertiaryFixed),
          ),
        ),
        SizedBox(height: context.fmSpace(16)),
        Text('Connect Food Manager to Alexa',
            style: TextStyle(color: colors.onSurface, fontSize: 20, fontWeight: FontWeight.w800)),
        SizedBox(height: context.fmSpace(12)),
        Text(
          'In the Alexa app, find the "Food Manager" skill and enable it. If it is already enabled, disable it '
          'and enable it again. Sign in there with the same method you use in Food Manager (Amazon, Google, '
          'Microsoft or email). Used a different one? You can add it here afterwards. Then tap below to check '
          'the connection.'
          '\n\n'
          'When it works, this list becomes your Alexa voice list.',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14, height: 1.45),
        ),
        SizedBox(height: context.fmSpace(24)),
        _primaryButton(
          colors,
          key: const Key('connect-flow-confirm'),
          onPressed: _confirm,
          label: 'Check connection',
        ),
      ]);

  Widget _working(FmColorScheme colors, String label) => _card(colors, <Widget>[
        SizedBox(height: context.fmSpace(16)),
        Center(child: CircularProgressIndicator(color: colors.primary)),
        SizedBox(height: context.fmSpace(24)),
        Semantics(
          liveRegion: true,
          child:
              Text(label, textAlign: TextAlign.center, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14)),
        ),
        SizedBox(height: context.fmSpace(16)),
      ]);

  Widget _success(BuildContext context, FmColorScheme colors) => _card(colors, <Widget>[
        Center(child: _SuccessCheckmark(reduceMotion: MediaQuery.of(context).disableAnimations)),
        SizedBox(height: context.fmSpace(16)),
        Text('Connected',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurface, fontSize: 20, fontWeight: FontWeight.w800)),
        SizedBox(height: context.fmSpace(8)),
        Text(
          widget.connectionService.lastDesignationSkipped == 'not_owner'
              ? "You're connected, but this list wasn't set as your Alexa voice list because you "
                  "don't own it. Choose a list you own in Settings."
              : widget.connectionService.status.value?.designatedListName != null
                  ? 'Alexa is now using "${widget.connectionService.status.value!.designatedListName}".'
                  : "You're connected. Choose which list Alexa should use.",
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14, height: 1.45),
        ),
        SizedBox(height: context.fmSpace(12)),
        // The short phrases (open-testing feedback: the full one was a mouthful): one Item in
        // one go, or open the skill and keep adding until "that's all".
        Text(
          'Try saying: "Alexa, tell food manager bread", or "Alexa, open food manager" to add a few things.',
          key: const Key('connect-flow-phrase'),
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.onSurface, fontSize: 14, fontWeight: FontWeight.w600, height: 1.45),
        ),
        SizedBox(height: context.fmSpace(24)),
        _primaryButton(
          colors,
          key: const Key('connect-flow-done'),
          onPressed: () => Navigator.of(context).maybePop(),
          label: 'Done',
        ),
      ]);
}

/// One-time fade/scale entrance for the connect flow's success icon —
/// a genuine milestone the user has been actively waiting for, sometimes
/// after retrying, so it earns a clearer moment than a routine state
/// change (MOTION-HAPTICS-SOUND-AUDIT.md §7). Plays once on mount, never
/// loops; skips straight to the settled state under the OS reduce-motion
/// setting.
class _SuccessCheckmark extends StatelessWidget {
  const _SuccessCheckmark({required this.reduceMotion});

  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      tween: Tween<double>(begin: reduceMotion ? 1 : 0, end: 1),
      builder: (BuildContext context, double t, Widget? child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.7 + (0.3 * t), child: child),
      ),
      child: Icon(Icons.check_circle, color: context.fmColors.primary, size: 48),
    );
  }
}
