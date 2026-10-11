import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';

/// Header for pushed sub-pages (Alexa connect / help): back arrow, "FOOD MANAGER" eyebrow and a
/// title, on the same translucent surface strip as the root tabs' header (`ComingSoonHeader`,
/// `SettingsPage._header`). Must be built under a `Theme(data: FmAppTheme.of(...))` so
/// `context.fmColors` resolves to the light scheme.
class FmSubPageHeader extends StatelessWidget {
  const FmSubPageHeader({required this.title, super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Container(
      constraints: const BoxConstraints(minHeight: 64), // grows with the text scale rather than clipping
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest.withValues(alpha: 0.9),
        boxShadow: FmShadow.card,
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.arrow_back, color: colors.onSurface),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'FOOD MANAGER',
                  style:
                      TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: colors.primary),
                ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: colors.onSurface),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
