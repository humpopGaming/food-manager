// The "+N More" chip a free user sees after the options they can pick; opens the paywall. Sized and
// styled like the Quick suggestions chips on Manage Categories (28dp pill, pale fill, no border,
// 11sp label with a leading emoji), with the "+N More" idea from the Stitch "Edit List Sheet -
// Sprout Market" screen. The same chip is used for colours and for icons.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

class FmMoreOptionsPill extends StatelessWidget {
  const FmMoreOptionsPill({required this.label, required this.emoji, required this.onTap, super.key});

  /// Caption, e.g. `+12 More`.
  final String label;
  final String emoji;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Semantics(
      button: true,
      label: '$label, unlock with Premium',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(FmRadius.pill),
          ),
          // A Row (not `alignment:`) so the chip wraps its label instead of stretching.
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '$emoji $label',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontWeight: FontWeight.w500,
                  fontSize: 11,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
