import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/guided_tour_service.dart';
import '../services/settings_service.dart';
import 'analytics_disclosure.dart';

/// First launch: on a fresh install, offers the guided tour ("Start tour" / "Not now"), then shows
/// the one-time analytics notice once the tour is over, so the two never overlap. Someone updating
/// from an earlier version is never offered it (see [SettingsService.claimOnboardingTour]).
Future<void> showFirstLaunchIntro(
  GlobalKey<NavigatorState> navigator,
  SettingsService settings,
  GuidedTourService tour,
) async {
  if (await settings.claimOnboardingTour()) {
    final BuildContext? context = navigator.currentContext;
    if (context != null && context.mounted) {
      final Brightness brightness = Theme.of(context).brightness;
      final bool? start = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: FmColorScheme.resolve(brightness).surfaceContainerLowest,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(FmRadius.sheet))),
        builder: (BuildContext context) =>
            Theme(data: FmAppTheme.of(brightness), child: const _TourOfferSheet()),
      );
      if (start == true) await tour.start(TourSource.firstLaunch);
    }
  }
  final BuildContext? context = navigator.currentContext;
  if (context != null && context.mounted) {
    await maybeShowAnalyticsDisclosure(context, settings);
  }
}

class _TourOfferSheet extends StatelessWidget {
  const _TourOfferSheet();

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Welcome to Food Manager',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.3, color: colors.primary)),
            const SizedBox(height: 6),
            Text('Take a quick tour?',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, height: 1.2, color: colors.textHi)),
            const SizedBox(height: 8),
            Text(
              'We’ll point out the main parts of the app, one at a time. It takes under a minute, and you '
              'can take it again from Settings.',
              style: TextStyle(fontSize: 15, height: 1.45, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const Key('first-launch-start-tour'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Start tour'),
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              key: const Key('first-launch-not-now'),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('Not now', style: TextStyle(color: colors.onSurfaceVariant)),
            ),
          ],
        ),
      ),
    );
  }
}
