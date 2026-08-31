import 'package:flutter/material.dart';

import '../services/alexa_connection_service.dart';
import '../services/analytics_service.dart' show ReconciliationChoice;
import '../theme.dart';

/// Shown when the account the Alexa link completed as differs from the one the app was signed in
/// as (FR-033) — never a silent switch, never a silent mismatch (SC-005). Names both accounts and
/// offers two consistent resolutions.
class AlexaReconciliationCard extends StatelessWidget {
  const AlexaReconciliationCard({required this.connectionService, super.key});

  final AlexaConnectionService connectionService;

  @override
  Widget build(BuildContext context) {
    final String previous = connectionService.lastPreviousGoogleSubject ?? 'your previous account';
    final String current = connectionService.status.value?.email ?? 'the new account';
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
            onPressed: () => connectionService.resolveReconciliation(ReconciliationChoice.adoptNew),
            child: Text('Use $current on this device'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('reconcile-relink'),
            onPressed: () => connectionService.resolveReconciliation(ReconciliationChoice.relinkCurrent),
            child: Text('Re-link as $previous'),
          ),
        ],
      ),
    );
  }
}
