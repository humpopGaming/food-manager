import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';

/// A one-line tip near the top of a page, about a feature the user hasn't tried yet, with a close
/// button. Quiet on purpose: a light tint of the one green, never a second accent.
class FmTipBanner extends StatelessWidget {
  const FmTipBanner({required this.text, required this.onClose, super.key});

  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Container(
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(FmRadius.card),
        ),
        padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
        child: Row(
          children: <Widget>[
            Icon(Icons.lightbulb_outline, size: 18, color: colors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                label: 'Tip',
                child: Text(text, style: TextStyle(fontSize: 14, height: 1.35, color: colors.onSurface)),
              ),
            ),
            IconButton(
              key: const Key('tip-close'),
              tooltip: 'Hide tip',
              onPressed: onClose,
              icon: Icon(Icons.close, size: 18, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
