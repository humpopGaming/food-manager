import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';

/// A phone-shaped frame around one or two app screenshots, the hero image of a paywall slide.
/// With two screenshots the first sits behind and tilted, the last in front, like a pair of
/// cards. A missing or unreadable asset shows a plain placeholder with [fallbackIcon] instead of
/// an error, so a slide is never broken by a missing picture. Must be built under a
/// `Theme(data: FmAppTheme.of(...))`.
class FmPhoneFrame extends StatelessWidget {
  const FmPhoneFrame(
      {required this.screenshots,
      required this.fallbackIcon,
      required this.semanticLabel,
      super.key});

  final List<String> screenshots;
  final IconData fallbackIcon;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final double height = box.maxHeight.isFinite ? box.maxHeight : 360;
          final bool pair = screenshots.length > 1;
          // Phone proportion of the captured screenshots (1080 x 2400 → 9:20).
          final double phoneHeight = height * (pair ? 0.94 : 1);
          final double phoneWidth =
              math.min(phoneHeight * 0.45, box.maxWidth * (pair ? 0.5 : 0.62));
          return SizedBox(
            height: height,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: <Widget>[
                for (int i = 0; i < screenshots.length; i++)
                  Transform.translate(
                    offset: pair
                        ? Offset(
                            (i == screenshots.length - 1 ? 1 : -1) *
                                phoneWidth *
                                0.42,
                            i == 0 ? -4 : 8)
                        : Offset.zero,
                    child: Transform.rotate(
                      angle: pair
                          ? (i == screenshots.length - 1 ? 0.04 : -0.04)
                          : 0,
                      child: _Phone(
                        asset: screenshots[i],
                        width: phoneWidth,
                        height: phoneWidth / 0.45,
                        fallbackIcon: fallbackIcon,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Phone extends StatelessWidget {
  const _Phone(
      {required this.asset,
      required this.width,
      required this.height,
      required this.fallbackIcon});

  final String asset;
  final double width;
  final double height;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    const double bezel = 5;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(bezel),
      decoration: BoxDecoration(
        color: colors.onSurface,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const <BoxShadow>[
          BoxShadow(
              color: Color(0x3322201C), blurRadius: 24, offset: Offset(0, 12)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22 - bezel),
        child: Image.asset(
          asset,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          excludeFromSemantics: true,
          errorBuilder:
              (BuildContext context, Object error, StackTrace? stack) =>
                  ColoredBox(
            color: colors.canvas,
            child: Center(
                child: Icon(fallbackIcon,
                    size: width * 0.3, color: colors.greenMuted)),
          ),
        ),
      ),
    );
  }
}
