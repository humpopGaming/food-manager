import 'package:flutter/material.dart';

import '../services/settings_service.dart';
import '../theme.dart';

/// First-run one-line analytics disclosure (spec 012, FR-038). A single **"Got it"**
/// acknowledgement — **not** a blocking accept/reject — pointing at the Settings toggle. Shown
/// once, gated on [SettingsService.getAnalyticsDisclosureSeen]; never reappears once acknowledged.
class AnalyticsDisclosureSheet extends StatelessWidget {
  const AnalyticsDisclosureSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              'Food Manager collects anonymous usage data to improve the app. It never includes '
              'your lists, items, email or name. You can turn this off in Settings → Privacy.',
              style: TextStyle(color: AppColors.textPrimary, height: 1.5),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('analytics-disclosure-got-it'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the disclosure once and records that it was seen. A no-op after the first time.
Future<void> maybeShowAnalyticsDisclosure(BuildContext context, SettingsService settings) async {
  if (await settings.getAnalyticsDisclosureSeen()) {
    return;
  }
  if (!context.mounted) {
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surfaceCard,
    isDismissible: false,
    builder: (_) => const AnalyticsDisclosureSheet(),
  );
  await settings.setAnalyticsDisclosureSeen(true);
}
