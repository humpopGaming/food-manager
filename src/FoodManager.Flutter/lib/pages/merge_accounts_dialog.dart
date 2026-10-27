import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/signed_in_account.dart';
import '../services/auth_service.dart';

/// Asks the user to confirm merging another Food Manager account into the one they are signed in to
/// (spec 030, User Story 4). Reached after they proved a sign-in method that already belongs to
/// another account; nothing has changed yet. Returns `true` if the merge happened, `false` if they
/// cancelled or it could not be done.
///
/// It says plainly what moves, and — before the user commits — that when both accounts have an
/// Alexa link or a voice list, this (the signed-in) account's are kept (gate 2 decision).
Future<bool> showMergeAccountsDialog(BuildContext context, AuthService authService, MergeOffer offer) async {
  final Brightness brightness = Theme.of(context).brightness;
  final bool? merged = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext dialogContext) => Theme(
      data: FmAppTheme.of(brightness),
      child: MergeAccountsDialog(authService: authService, offer: offer),
    ),
  );
  return merged ?? false;
}

class MergeAccountsDialog extends StatefulWidget {
  const MergeAccountsDialog({required this.authService, required this.offer, super.key});

  final AuthService authService;
  final MergeOffer offer;

  @override
  State<MergeAccountsDialog> createState() => _MergeAccountsDialogState();
}

class _MergeAccountsDialogState extends State<MergeAccountsDialog> {
  bool _busy = false;
  String? _message;
  bool _offline = false;
  bool _expired = false;

  Future<void> _merge() async {
    setState(() {
      _busy = true;
      _message = null;
      _offline = false;
    });
    final AuthResult result = await widget.authService.merge(widget.offer);
    if (!mounted) return;
    if (result.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _offline = result.failure == AuthFailure.offline;
      _expired = result.failure == AuthFailure.ticketInvalid;
      _message = switch (result.failure) {
        AuthFailure.offline => 'No connection. Merging needs the internet.',
        AuthFailure.ticketInvalid =>
          'This request expired. To try again, add the sign-in method again from Linked sign-in methods.',
        AuthFailure.signedOut => "You're signed out. Sign in again to continue.",
        _ => 'Something went wrong. Nothing was merged. Try again.',
      };
    });
  }

  String _providers(List<String> providers) =>
      providers.isEmpty ? 'its sign-in methods' : providers.map(SignInProvider.displayName).join(', ');

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final MergeOffer offer = widget.offer;
    // The server only sends an address it has verified; otherwise say which provider it is.
    final String who = (offer.otherEmail != null && offer.otherEmail!.isNotEmpty)
        ? offer.otherEmail!
        : (offer.otherProviders.isEmpty
            ? 'the other account'
            : 'the ${offer.otherProviders.map(SignInProvider.displayName).join(' / ')} account');

    final List<String> moves = <String>[
      'All of its sign-in methods (${_providers(offer.otherProviders)}) can then sign in to this account.',
      'Devices signed in to $who stay signed in, as this account.',
      if (offer.otherAlexaLinked && !offer.currentAlexaLinked) 'Its Alexa link moves to this account.',
      if (offer.otherHasVoiceList && !offer.currentHasVoiceList) 'Its Alexa voice list moves to this account.',
    ];

    return AlertDialog(
      backgroundColor: colors.surfaceContainerLowest,
      scrollable: true,
      title: Text('This sign-in belongs to another Food Manager account',
          style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w800, fontSize: 20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Merge $who into the account you are signed in to? Afterwards there is one account with all of these:',
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14, height: 1.45),
          ),
          if (offer.currentWins)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                "Both accounts have Alexa set up. This account's Alexa link and voice list are kept; the other account's are removed.",
                style: TextStyle(color: colors.onSurface, fontSize: 14, height: 1.45, fontWeight: FontWeight.w700),
              ),
            ),
          const SizedBox(height: 12),
          for (final String line in moves)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.check_circle_outline, size: 18, color: colors.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(line, style: TextStyle(color: colors.onSurface, fontSize: 14, height: 1.4))),
                ],
              ),
            ),
          Text('Your Shopping Lists stay on this device. Nothing changes until you tap Merge accounts.',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13, height: 1.4)),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(_message!,
                    style: TextStyle(color: colors.red, fontSize: 14, height: 1.4, fontWeight: FontWeight.w600)),
              ),
            ),
        ],
      ),
      actions: <Widget>[
        if (_offline)
          TextButton(
            key: const Key('merge-retry'),
            onPressed: _busy ? null : _merge,
            style: TextButton.styleFrom(minimumSize: const Size(64, 48), foregroundColor: colors.primary),
            child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          style: TextButton.styleFrom(minimumSize: const Size(64, 48), foregroundColor: colors.onSurfaceVariant),
          child: Text(_expired ? 'Close' : 'Cancel'),
        ),
        if (!_expired)
          ElevatedButton(
            key: const Key('merge-confirm'),
            onPressed: _busy ? null : _merge,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(64, 48),
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
            ),
            child: _busy
                ? Semantics(
                    label: 'Merging accounts…',
                    liveRegion: true,
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: colors.onPrimary)))
                : const Text('Merge accounts', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
      ],
    );
  }
}
