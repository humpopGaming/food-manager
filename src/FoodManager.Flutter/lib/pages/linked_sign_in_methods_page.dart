import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/signed_in_account.dart';
import '../services/auth_service.dart';
import 'merge_accounts_dialog.dart';
import 'sign_in_page.dart';

/// Starts the "add a sign-in method" flow (spec 030): the sign-in page in add mode. If it attaches
/// the method the account's list is refreshed and [onChanged] runs; if the method belongs to another
/// Food Manager account the caller is told through the page's [MergeOffer] and the user is asked
/// to confirm a merge before anything changes. Shared by Settings' "Linked sign-in methods" page and
/// the Alexa troubleshooting page's "Add a sign-in method" button.
Future<void> startAddSignInMethodFlow(
  BuildContext context,
  AuthService authService, {
  VoidCallback? onChanged,
}) async {
  final Object? result = await Navigator.of(context).push<Object?>(
    MaterialPageRoute<Object?>(
      settings: const RouteSettings(name: '/settings/sign-in/add'),
      builder: (_) => SignInPage(authService: authService, addMode: true),
    ),
  );
  if (result == true) {
    unawaited(authService.refreshMethods());
    onChanged?.call();
  } else if (result is MergeOffer && context.mounted) {
    // The method belongs to another account: nothing has changed yet. Only an explicit "Merge
    // accounts" in the confirmation moves anything.
    if (await showMergeAccountsDialog(context, authService, result)) {
      unawaited(authService.refreshMethods());
      onChanged?.call();
    }
  }
}

/// Settings > Linked sign-in methods: every way the signed-in account can sign in, with Remove
/// (never for the last one) and "Add a sign-in method". Shows the cached list at once and refreshes
/// it from the server; offline it keeps the cached list, says so, and offers Retry. Pages bind
/// only: every rule lives in [AuthService] and the server.
class LinkedSignInMethodsPage extends StatefulWidget {
  const LinkedSignInMethodsPage({required this.authService, this.onChanged, super.key});

  final AuthService authService;

  /// Called after a method was added, removed or merged, so the caller can refresh what depends on
  /// the account (for example the Alexa connection status).
  final VoidCallback? onChanged;

  @override
  State<LinkedSignInMethodsPage> createState() => _LinkedSignInMethodsPageState();
}

class _LinkedSignInMethodsPageState extends State<LinkedSignInMethodsPage> {
  bool _busy = false;
  // Reading the list from the server in the background: shown as an "Updating…" row, but it must
  // not block Add (the cached list is already on screen and usable).
  bool _refreshing = false;
  String? _message;
  bool _offlineList = false;
  // Set when the server said it was busy: Remove is offered again once the Retry-After has passed.
  bool _coolingDown = false;
  Timer? _coolDownTimer;

  static const String _offlineListMessage = 'No connection. Showing your last known list.';

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _coolDownTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    final AuthResult result = await widget.authService.refreshMethods();
    if (!mounted) return;
    setState(() {
      _refreshing = false;
      _offlineList = result.failure == AuthFailure.offline;
      _message = result.failure == AuthFailure.offline
          ? _offlineListMessage
          : (result.ok || result.failure == AuthFailure.signedOut ? null : 'Something went wrong. Try again.');
    });
    if (result.failure == AuthFailure.signedOut) {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  Future<void> _remove(SignInMethodInfo method) async {
    final bool? confirmed = await _confirmRemove(method);
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final AuthResult result = await widget.authService.removeMethod(method);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _offlineList = false;
      _message = switch (result.failure) {
        null => null,
        AuthFailure.offline => 'No connection. Removing a sign-in method needs the internet.',
        AuthFailure.lastMethod => "This is your only sign-in method, so it can't be removed.",
        AuthFailure.signedOut => null,
        AuthFailure.busy => 'Busy right now. Try again in a moment.',
        _ => 'Something went wrong. Try again.',
      };
    });
    if (result.failure == AuthFailure.busy) _startCoolDown(result.retryAfterSeconds ?? 5);
    if (result.ok) widget.onChanged?.call();
    if (result.failure == AuthFailure.signedOut) unawaited(Navigator.of(context).maybePop());
  }

  void _startCoolDown(int seconds) {
    _coolDownTimer?.cancel();
    setState(() => _coolingDown = true);
    _coolDownTimer = Timer(Duration(seconds: seconds.clamp(1, 30)), () {
      if (mounted) setState(() => _coolingDown = false);
    });
  }

  Future<void> _add() => startAddSignInMethodFlow(context, widget.authService, onChanged: widget.onChanged);

  /// `showDialog` attaches to the root overlay, outside this page's own `Theme`, so the dialog
  /// resolves its own (same reason as `SettingsPage._confirm`).
  Future<bool?> _confirmRemove(SignInMethodInfo method) {
    final Brightness brightness = Theme.of(context).brightness;
    final FmColorScheme colors = FmColorScheme.resolve(brightness);
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => Theme(
        data: FmAppTheme.of(brightness),
        child: AlertDialog(
          backgroundColor: colors.surfaceContainerLowest,
          title: Text('Remove sign-in method?', style: TextStyle(color: colors.onSurface)),
          content: Text(
            "You'll no longer be able to sign in with ${method.label}. Your lists and your Alexa link stay as they are.",
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            TextButton(
              key: const Key('linked-method-remove-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(foregroundColor: colors.red),
              child: const Text('Remove'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                  const FmSubPageHeader(title: 'Linked sign-in methods'),
                  Expanded(
                    child: ValueListenableBuilder<SignedInAccount?>(
                      valueListenable: widget.authService.account,
                      builder: (BuildContext context, SignedInAccount? account, _) =>
                          _content(colors, account?.methods ?? const <SignInMethodInfo>[]),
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

  Widget _content(FmColorScheme colors, List<SignInMethodInfo> methods) {
    final bool onlyOne = methods.length <= 1;
    return ListView(
      padding: context.fmDense(const EdgeInsets.fromLTRB(16, 16, 16, 28)),
      children: <Widget>[
        Text(
          'These are the ways you can sign in to this Food Manager account. Use any of them, including the one you used in the Alexa app.',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14, height: 1.45),
        ),
        SizedBox(height: context.fmSpace(16)),
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(FmRadius.cardOuter),
            boxShadow: FmShadow.card,
          ),
          child: Column(
            children: <Widget>[
              for (int i = 0; i < methods.length; i++) _row(colors, methods[i], i, canRemove: !onlyOne),
              if (methods.isEmpty)
                Padding(
                  padding: context.fmDense(const EdgeInsets.all(20)),
                  child: Text("You're signed out.", style: TextStyle(color: colors.onSurfaceVariant)),
                ),
            ],
          ),
        ),
        if (onlyOne && methods.isNotEmpty)
          Padding(
            padding: context.fmDense(const EdgeInsets.fromLTRB(4, 10, 4, 0)),
            child: Text(
              'Your only sign-in method. Delete your account to remove it.',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13, height: 1.4),
            ),
          ),
        // The "Updating…" row always takes its space, so the message and Retry below it do not jump
        // when it appears or disappears. The slot is the row itself (an invisible twin when idle), so
        // it grows with the text scale instead of clipping at large text sizes. The spinner is
        // decoration; the live-region text is what a screen reader announces.
        Padding(
          key: const Key('linked-methods-slot'),
          padding: context.fmDense(const EdgeInsets.only(top: 14)),
          child: (_refreshing || _busy)
              ? Row(
                  key: const Key('linked-methods-refreshing'),
                  children: <Widget>[
                    ExcludeSemantics(
                      child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary)),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Semantics(
                        liveRegion: true,
                        child: Text('Updating…', style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14)),
                      ),
                    ),
                  ],
                )
              : ExcludeSemantics(
                  child: Row(
                    children: <Widget>[
                      const SizedBox(width: 28, height: 18),
                      Text(' ', style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
        ),
        if (_message != null)
          Padding(
            padding: context.fmDense(const EdgeInsets.only(top: 14)),
            child: Semantics(
              liveRegion: true,
              child: Text(_message!,
                  style: TextStyle(color: colors.red, fontSize: 14, height: 1.4, fontWeight: FontWeight.w600)),
            ),
          ),
        if (_offlineList)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('linked-methods-retry'),
              onPressed: (_busy || _refreshing) ? null : _refresh,
              style: TextButton.styleFrom(minimumSize: const Size(64, 48), foregroundColor: colors.primary),
              child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        SizedBox(height: context.fmSpace(20)),
        ElevatedButton.icon(
          key: const Key('linked-methods-add'),
          onPressed: _busy ? null : _add,
          icon: const Icon(Icons.add, size: 20),
          label: const Text('Add a sign-in method', style: TextStyle(fontWeight: FontWeight.w700)),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    );
  }

  IconData _iconFor(String provider) {
    switch (provider) {
      case SignInProvider.amazon:
        return Icons.shopping_bag_outlined;
      case SignInProvider.google:
        return Icons.account_circle_outlined;
      case SignInProvider.microsoft:
        return Icons.grid_view_outlined;
      default:
        return Icons.mail_outline;
    }
  }

  Widget _row(FmColorScheme colors, SignInMethodInfo method, int index, {required bool canRemove}) {
    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      decoration: BoxDecoration(
        border: index == 0 ? null : Border(top: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: <Widget>[
          Icon(_iconFor(method.provider), color: colors.onSurfaceVariant, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(method.label,
                key: Key('linked-method-label-$index'),
                style: TextStyle(color: colors.onSurface, fontSize: 15, fontWeight: FontWeight.w600)),
          ),
          TextButton(
            key: Key('linked-method-remove-$index'),
            onPressed: (!canRemove || _busy || _coolingDown) ? null : () => _remove(method),
            style: TextButton.styleFrom(minimumSize: const Size(64, 48), foregroundColor: colors.red),
            // "Remove" alone is identical on every row: name the method for screen readers.
            child: Semantics(
              label: 'Remove ${_spoken(method)}',
              excludeSemantics: true,
              child: const Text('Remove', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  static String _spoken(SignInMethodInfo method) {
    final String name = SignInProvider.displayName(method.provider);
    final String? address = method.email;
    return address == null || address.isEmpty ? name : '$name, $address';
  }
}
