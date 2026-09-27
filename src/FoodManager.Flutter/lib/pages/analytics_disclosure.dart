import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/settings_service.dart';

/// First-run one-line analytics disclosure (spec 012, FR-038). A single **"Got it"**
/// acknowledgement — **not** a blocking accept/reject — pointing at the Settings toggle. Shown
/// once, gated on [SettingsService.getAnalyticsDisclosureSeen]; never reappears once acknowledged.
class AnalyticsDisclosureSheet extends StatelessWidget {
  const AnalyticsDisclosureSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Food Manager collects anonymous usage data to improve the app. It never includes '
              'your lists, items, email or name. You can turn this off in Settings → Food Manager.',
              style: TextStyle(color: colors.onSurface, fontSize: 14, height: 1.5),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              key: const Key('analytics-disclosure-got-it'),
              onPressed: () => Navigator.of(context).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Got it', style: TextStyle(fontWeight: FontWeight.w700)),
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
  // The sheet's route attaches to the root Navigator, outside any page's local `Theme`, so wrap
  // it explicitly (same pitfall documented on `destructive_confirm_dialog.dart`).
  final Brightness brightness = Theme.of(context).brightness;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: FmColorScheme.resolve(brightness).surfaceContainerLowest,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(FmRadius.sheet))),
    isDismissible: false,
    builder: (_) => Theme(data: FmAppTheme.of(brightness), child: const AnalyticsDisclosureSheet()),
  );
  await settings.setAnalyticsDisclosureSeen(true);
}
