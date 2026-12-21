import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/app_services.dart';
import '../services/feature_tips_service.dart';

/// Shows the current tip for [screen] (see [FeatureTipsService]), or nothing: none left, tips
/// turned off, or the guided tour running.
class FeatureTipSlot extends StatelessWidget {
  const FeatureTipSlot({
    required this.services,
    required this.screen,
    this.hasItems = false,
    this.skip = const <AppFeature>{},
    super.key,
  });

  final AppServices services;
  final TipScreen screen;
  final bool hasItems;
  final Set<AppFeature> skip;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[services.featureTips, services.guidedTour.current]),
      builder: (BuildContext context, Widget? _) {
        final FeatureTip? tip =
            services.guidedTour.isRunning ? null : services.featureTips.tipFor(screen, hasItems: hasItems, skip: skip);
        return AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: tip == null
              ? const SizedBox(width: double.infinity)
              : FmTipBanner(
                  key: ValueKey<AppFeature>(tip.feature),
                  text: tip.text,
                  onClose: () => services.featureTips.dismiss(tip.feature),
                ),
        );
      },
    );
  }
}
