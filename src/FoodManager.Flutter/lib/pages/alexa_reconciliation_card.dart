import 'package:flutter/material.dart';

import '../services/alexa_connection_service.dart';
import '../services/analytics_service.dart' show ReconciliationChoice;
import '../theme.dart';

/// Shown when the account the Alexa link completed as differs from the one the app was signed in
/// as (FR-033) — never a silent switch, never a silent mismatch (SC-005). Names both accounts and
/// offers two consistent resolutions.
class AlexaReconciliationCard extends StatefulWidget {
  const AlexaReconciliationCard({required this.connectionService, super.key});

  final AlexaConnectionService connectionService;

  @override
  State<AlexaReconciliationCard> createState() => _AlexaReconciliationCardState();
}

class _AlexaReconciliationCardState extends State<AlexaReconciliationCard> {
  bool _busy = false;

  Future<void> _resolve(ReconciliationChoice choice) async {
    // Disabled + awaited so a double-tap can't launch two connect attempts (Workstream D).
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.connectionService.resolveReconciliation(choice);
    } catch (e) {
      debugPrint('[AlexaReconciliation] $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't finish that. Try again.")),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String previous = widget.connectionService.lastPreviousGoogleSubject ?? 'your previous account';
    // Only ever the identity this device legitimately holds (its own refreshed status). After a
    // server hard-rejection there is none — the 409 deliberately discloses nothing about the
    // account that completed the link — so the card names it generically rather than leaking a
    // stranger's email to whoever holds the nonce.
    // After a hard 409 the service never refreshed with the completing account, so
    // `status.value?.email` still holds the *initiating* identity — showing it here would label the
    // user's own account as the one Alexa linked as. Stay generic in that case.
    final String? known = widget.connectionService.lastMismatchWasHardRejection
        ? null
        : widget.connectionService.status.value?.email;
    final bool hasEmail = known != null && known.isNotEmpty;
    final String current = hasEmail ? known : 'a different account';
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text('That was a different account',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Text(
            'You were signed in as $previous, but Alexa was linked as $current. '
            'Which account should this device use?',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('reconcile-adopt'),
            onPressed: _busy ? null : () => _resolve(ReconciliationChoice.adoptNew),
            child: Text(hasEmail ? 'Use $current on this device' : 'Use the new account on this device'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('reconcile-relink'),
            onPressed: _busy ? null : () => _resolve(ReconciliationChoice.relinkCurrent),
            child: Text('Re-link as $previous'),
          ),
        ],
      ),
    );
  }
}
