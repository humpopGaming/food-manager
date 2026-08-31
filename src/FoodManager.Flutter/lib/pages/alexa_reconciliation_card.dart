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
    final String current = widget.connectionService.lastCompletingEmail
        ?? widget.connectionService.status.value?.email
        ?? 'the new account';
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
            child: Text('Use $current on this device'),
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
