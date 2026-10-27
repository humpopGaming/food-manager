import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../models/signed_in_account.dart' show MergeOffer, SignInProvider;
import '../services/auth_service.dart';

enum _Step { chooser, email, code }

/// Sign in (spec 030): a method chooser (Amazon, Google, Microsoft, email), then for email an
/// address step and a code step. Pops with `true` once signed in.
///
/// With [addMode] the user is already signed in and is adding another way to sign in to the same
/// account: every method proves itself the same way but is attached to the account instead of
/// signing in again. The page then pops with `true`, or with a [MergeOffer] when the method turned
/// out to belong to a different Food Manager account (nothing has changed yet; the caller asks the
/// user to confirm). Pages bind only: every network
/// call, rule and message input lives in [AuthService]; this widget holds screen state (the step,
/// what is in flight, which message to show).
///
/// Nothing here blocks the shopping list: it is a pushed page the user can leave at any time with
/// Back. Every network step shows progress, times out in [AuthService]'s API client (15 s) and, when
/// the phone has no connection, says so with a Retry — never a spinner that hangs.
class SignInPage extends StatefulWidget {
  const SignInPage({required this.authService, this.addMode = false, super.key});

  final AuthService authService;

  /// Adding a method to the signed-in account rather than signing in.
  final bool addMode;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  _Step _step = _Step.chooser;
  bool _busy = false;
  String? _message;
  VoidCallback? _retry;
  Timer? _ticker;
  String _address = '';

  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _codeCtrl = TextEditingController();

  static const String _offlineMessage = 'No connection. Sign-in needs the internet.';

  @override
  void dispose() {
    _ticker?.cancel();
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  // ── Actions ────────────────────────────────────────────────────────────────

  /// Amazon, Google or Microsoft. Each can take a while (a browser tab, the account picker), so the
  /// chooser shows progress and every provider button is disabled meanwhile.
  Future<void> _signInWith(String provider) async {
    await _run(
      () => provider == SignInProvider.google
          ? widget.authService.signInWithGoogle(addToAccount: widget.addMode)
          : widget.authService.signInWithProvider(provider, addToAccount: widget.addMode),
      onOk: () {
        if (mounted) Navigator.of(context).pop(true);
      },
      retry: () => _signInWith(provider),
    );
  }

  void _showEmail() => setState(() {
        _step = _Step.email;
        _message = null;
        _retry = null;
      });

  void _changeAddress() {
    widget.authService.resetEmailEntry(_address);
    _ticker?.cancel();
    _codeCtrl.clear();
    setState(() {
      _step = _Step.email;
      _message = null;
      _retry = null;
    });
  }

  Future<void> _sendCode({bool resend = false}) async {
    final String address = resend ? _address : _emailCtrl.text.trim();
    if (address.isEmpty) {
      setState(() => _message = "That doesn't look like an email address.");
      return;
    }
    await _run(() => widget.authService.startEmailCode(address),
        onOk: () {
          _address = address;
          _codeCtrl.clear();
          setState(() => _step = _Step.code);
          _startTicker();
        },
        retry: () => _sendCode(resend: resend));
  }

  Future<void> _verify() async {
    final String code = _codeCtrl.text.trim();
    await _run(() => widget.authService.verifyEmailCode(_address, code, addToAccount: widget.addMode), onOk: () {
      if (mounted) Navigator.of(context).pop(true);
    }, retry: _verify, verifying: true);
  }

  /// Runs one network action: busy flag held and always released, result mapped to a message.
  Future<void> _run(Future<AuthResult> Function() action,
      {required VoidCallback onOk, required VoidCallback retry, bool verifying = false}) async {
    setState(() {
      _busy = true;
      _message = null;
      _retry = null;
    });
    AuthResult result;
    try {
      result = await action();
    } catch (_) {
      // AuthService returns failures as values; this is only a last-resort guard so the page can
      // never be left spinning.
      result = const AuthResult.failure(AuthFailure.failed);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.ok) {
      onOk();
      return;
    }
    final MergeOffer? offer = result.mergeOffer;
    if (offer != null) {
      // Not an error: the caller shows the merge confirmation.
      Navigator.of(context).pop(offer);
      return;
    }
    setState(() {
      _message = _messageFor(result, verifying: verifying);
      _retry = result.failure == AuthFailure.offline ? retry : null;
    });
  }

  String _messageFor(AuthResult result, {bool verifying = false}) {
    switch (result.failure!) {
      case AuthFailure.offline:
        return _offlineMessage;
      case AuthFailure.rateLimited:
        // Entering a code has its own limit, worded like the linking page; sending has another.
        return verifying
            ? 'Too many tries. Try again in ${_waitText(result.retryAfterSeconds ?? 60)}.'
            : 'Too many codes requested. Try again in ${_waitText(result.retryAfterSeconds ?? 60)}.';
      case AuthFailure.dailyLimit:
        return 'Too many tries. Try again tomorrow, or use another sign-in method.';
      case AuthFailure.busy:
        return 'Busy right now. Try again in a moment.';
      case AuthFailure.invalidAddress:
        return "That doesn't look like an email address.";
      case AuthFailure.unavailable:
        return "This sign-in method isn't available right now.";
      case AuthFailure.sendFailed:
        return "We couldn't send a code to that address. Check it, or use another sign-in method.";
      case AuthFailure.codeMismatch:
        final int left = result.attemptsLeft ?? 0;
        return left <= 0
            ? "That code isn't right."
            : "That code isn't right. $left ${left == 1 ? 'try' : 'tries'} left.";
      case AuthFailure.codeExpired:
        return 'That code has expired. Send a new one.';
      case AuthFailure.cancelled:
        return '';
      case AuthFailure.signedOut:
        return "You're signed out. Sign in again to continue.";
      case AuthFailure.failed:
      case AuthFailure.lastMethod:
      case AuthFailure.mergeRequired:
      case AuthFailure.ticketInvalid:
        return 'Something went wrong. Try again.';
    }
  }

  static String _waitText(int seconds) =>
      seconds >= 120 ? '${(seconds / 60).ceil()} minutes' : '$seconds ${seconds == 1 ? 'second' : 'seconds'}';

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // Pushed onto the app-root Navigator, outside any page's own Theme wrapper (same as the Alexa
    // connect page), so it resolves the light/dark Fm scheme itself.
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
                  FmSubPageHeader(title: widget.addMode ? 'Add a sign-in method' : 'Sign in'),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(FmRadius.cardOuter),
                          boxShadow: FmShadow.card,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: switch (_step) {
                            _Step.chooser => _chooser(colors),
                            _Step.email => _emailStep(colors),
                            _Step.code => _codeStep(colors),
                          },
                        ),
                      ),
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

  Text _heading(FmColorScheme colors, String text) =>
      Text(text, style: TextStyle(color: colors.onSurface, fontSize: 20, fontWeight: FontWeight.w800));

  Text _body(FmColorScheme colors, String text) =>
      Text(text, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14, height: 1.45));

  Widget _providerButton(FmColorScheme colors,
      {required Key key, required IconData icon, required String label, required VoidCallback onPressed}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton.icon(
        key: key,
        onPressed: _busy ? null : onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          foregroundColor: colors.onSurface,
          side: BorderSide(color: colors.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
      ),
    );
  }

  Widget _primaryButton(FmColorScheme colors,
      {required Key key, required String label, required String busyLabel, required VoidCallback onPressed}) {
    return ElevatedButton(
      key: key,
      onPressed: _busy ? null : onPressed,
      style: ElevatedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: _busy
          ? Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: colors.onPrimary),
                ),
                const SizedBox(width: 10),
                Text(busyLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            )
          : Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
    );
  }

  /// The one place a failure is shown, with Retry when the cause was connectivity.
  Widget _messageArea(FmColorScheme colors) {
    final String? message = _message;
    if (message == null || message.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            liveRegion: true,
            child: Text(message,
                style: TextStyle(color: colors.red, fontSize: 14, height: 1.4, fontWeight: FontWeight.w600)),
          ),
          if (_retry != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('sign-in-offline-retry'),
                onPressed: _busy ? null : _retry,
                style: TextButton.styleFrom(minimumSize: const Size(64, 48), foregroundColor: colors.primary),
                child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _chooser(FmColorScheme colors) => <Widget>[
        _heading(colors, widget.addMode ? 'Add a sign-in method' : 'Sign in to Food Manager'),
        const SizedBox(height: 8),
        _body(
            colors,
            widget.addMode
                ? 'Prove you own it and you can use it to sign in to this account too.'
                : 'Use Alexa and share lists with one account. Your shopping list works without one.'),
        const SizedBox(height: 20),
        _providerButton(colors,
            key: const Key('sign-in-amazon'),
            icon: Icons.shopping_bag_outlined,
            label: 'Continue with Amazon',
            onPressed: () => _signInWith(SignInProvider.amazon)),
        _providerButton(colors,
            key: const Key('sign-in-google'),
            icon: Icons.account_circle_outlined,
            label: 'Continue with Google',
            onPressed: () => _signInWith(SignInProvider.google)),
        _providerButton(colors,
            key: const Key('sign-in-microsoft'),
            icon: Icons.grid_view_outlined,
            label: 'Continue with Microsoft',
            onPressed: () => _signInWith(SignInProvider.microsoft)),
        _providerButton(colors,
            key: const Key('sign-in-email'),
            icon: Icons.mail_outline,
            label: 'Continue with email',
            onPressed: _showEmail),
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary)),
                const SizedBox(width: 10),
                Semantics(
                    liveRegion: true,
                    child: Text('Signing in…', style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14))),
              ],
            ),
          ),
        _messageArea(colors),
      ];

  List<Widget> _emailStep(FmColorScheme colors) => <Widget>[
        _heading(colors, 'Continue with email'),
        const SizedBox(height: 8),
        _body(colors, "We'll email you a 6-digit code. No password needed."),
        const SizedBox(height: 20),
        TextField(
          key: const Key('email-address-field'),
          controller: _emailCtrl,
          enabled: !_busy,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const <String>[AutofillHints.email],
          textInputAction: TextInputAction.done,
          autocorrect: false,
          onSubmitted: (_) => _sendCode(),
          decoration: _fieldDecoration(colors, label: 'Email address'),
        ),
        const SizedBox(height: 16),
        _primaryButton(colors,
            key: const Key('email-send-code'), label: 'Send code', busyLabel: 'Sending…', onPressed: _sendCode),
        _messageArea(colors),
      ];

  List<Widget> _codeStep(FmColorScheme colors) {
    final int wait = widget.authService.resendSecondsRemaining(_address);
    return <Widget>[
      _heading(colors, 'Check your email'),
      const SizedBox(height: 8),
      _body(colors, 'We sent a 6-digit code to $_address. It expires in 10 minutes.'),
      const SizedBox(height: 20),
      TextField(
        key: const Key('email-code-field'),
        controller: _codeCtrl,
        enabled: !_busy,
        keyboardType: TextInputType.number,
        autofillHints: const <String>[AutofillHints.oneTimeCode],
        inputFormatters: <TextInputFormatter>[
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(6),
        ],
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _verify(),
        style: TextStyle(fontSize: 22, letterSpacing: 6, color: colors.onSurface, fontWeight: FontWeight.w700),
        decoration: _fieldDecoration(colors, label: '6-digit code'),
      ),
      const SizedBox(height: 16),
      _primaryButton(colors,
          key: const Key('email-verify'),
          label: widget.addMode ? 'Add' : 'Sign in',
          busyLabel: 'Checking…',
          onPressed: _verify),
      _messageArea(colors),
      const SizedBox(height: 8),
      TextButton(
        key: const Key('email-resend'),
        onPressed: (_busy || wait > 0) ? null : () => _sendCode(resend: true),
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: colors.primary),
        child: Text(wait > 0 ? 'Resend code ($wait s)' : 'Resend code'),
      ),
      TextButton(
        key: const Key('email-change-address'),
        onPressed: _busy ? null : _changeAddress,
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: colors.onSurfaceVariant),
        child: const Text('Use a different address'),
      ),
    ];
  }

  InputDecoration _fieldDecoration(FmColorScheme colors, {required String label}) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: colors.canvas,
        border:
            OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: colors.border)),
        enabledBorder:
            OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: colors.border)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: colors.primary, width: 2)),
      );
}
