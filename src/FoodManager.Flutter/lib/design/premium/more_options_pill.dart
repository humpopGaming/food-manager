// The "+N More" pill a free user sees after the options they can pick; opens the paywall. Shape and
// styling follow the Stitch "Edit List Sheet - Sprout Market" screen (`aria-label="More colors"`):
// a pill at the end of the swatch row, same height as the swatches, pale fill, hairline border,
// green label, a small emoji and a short "+N More" caption. The same pill is used for icons.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

class FmMoreOptionsPill extends StatelessWidget {
  const FmMoreOptionsPill({
    required this.label,
    required this.emoji,
    required this.onTap,
    this.height = 28,
    this.radius = FmRadius.pill,
    super.key,
  });

  /// Caption, e.g. `+12 More`.
  final String label;
  final String emoji;
  final VoidCallback onTap;

  /// Height of the visible pill, matched to the swatches or icon tiles it sits beside. The tap
  /// area is always at least 48dp.
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Semantics(
      button: true,
      label: '$label, unlock with Premium',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            widthFactor: 1,
            child: Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                border: Border.all(color: colors.outlineVariant),
                borderRadius: BorderRadius.circular(radius),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(emoji, style: const TextStyle(fontSize: 12)),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
