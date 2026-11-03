import 'package:flutter/material.dart';

import '../tokens/colors.dart';

/// The in-house advert shown above the bottom navigation bar while the user has not paid
/// (#74). It is Food Manager's own promotion for removing ads, not a third-party ad; the real ad
/// network replaces it in the final phase (RELEASE-CHECKLIST.md §7). Must be built under a
/// `Theme(data: FmAppTheme.of(...))`.
class FmHouseAdBanner extends StatelessWidget {
  const FmHouseAdBanner({required this.onTap, super.key});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Semantics(
      button: true,
      label: 'Advert. Remove ads',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: colors.tertiaryFixed,
            border: Border(top: BorderSide(color: colors.outlineVariant, width: 1)),
          ),
          child: Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  border: Border.all(color: colors.onTertiaryFixed.withValues(alpha: 0.5)),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text('Ad',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: colors.onTertiaryFixed)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Enjoying Food Manager? Go Premium for recipes, meal planning and no ads.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.onTertiaryFixed),
                ),
              ),
              const SizedBox(width: 8),
              Text('Remove ads', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: colors.primary)),
            ],
          ),
        ),
      ),
    );
  }
}
