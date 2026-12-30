import 'package:flutter/material.dart';

import '../design/design.dart';
import '../design/core/app_mark.dart';

/// Shared body for the Pantry & Fridge and Recipes root tabs — both trace to
/// the same Stitch screen ("Coming Soon - Pantry & Recipes"), which is
/// itself one generic placeholder reused for either destination via its own
/// bottom-nav links, not two separate mockups.
///
/// Stitch's real markup for that screen only has content in its "Interactive
/// Early Access Notification Widget" section — the "Hero Spotlight" and
/// "Dual Feature Preview" sections are empty comments, never actually
/// generated — and that widget's content is a "Notify our Family Hub"
/// toggle plus a hardcoded family email (`the.miller.home@sprout.family`),
/// neither of which trace to anything in this app's real data model (no
/// family-hub or email-notification feature exists). Per the same
/// "drop fictional content" precedent already applied to My Lists'
/// Archive/Recipes sections (STITCH-HANDOVER.md §14), that widget isn't
/// rebuilt — this keeps the header/nav chrome and typography language from
/// Stitch's screen, with a plain, honest "coming soon" message in place of
/// the fictional widget.
class ComingSoonBody extends StatelessWidget {
  const ComingSoonBody({required this.icon, required this.title, required this.message, super.key});

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: colors.primaryFixed, shape: BoxShape.circle),
              child: Icon(icon, size: 34, color: colors.onPrimaryFixed),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: colors.onSurface),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 24),
            // Stitch's own "Micro-Quote / Brand Whisper" flourish
            // (coming-soon.html) — generic branding copy, not a fictional
            // feature, kept as-is.
            Text(
              '"Good food begins with a calm kitchen."',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: colors.tertiary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Header shared by every root tab that isn't My Lists' own (which additionally
/// carries the offline indicator and list-options menu — both List-specific).
/// Mirrors `ListsHomePage._header`'s logo badge + eyebrow + title language
/// (STITCH-HANDOVER.md's header markup) for visual consistency across tabs.
class ComingSoonHeader extends StatelessWidget {
  const ComingSoonHeader({required this.title, super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Container(
      // Grows with the phone's text size instead of clipping (#154).
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest.withValues(alpha: 0.9),
        boxShadow: FmShadow.card,
      ),
      child: Row(
        children: <Widget>[
          const FmAppMark(),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'FOOD MANAGER',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: colors.primary),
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
