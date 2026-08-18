// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724). No `components/` `.prompt.md`
// entry exists for this element — `components/settings/SettingsRow.prompt.md`
// only describes it in prose ("Group 3-5 inside a `--fm-surface-card` block
// with `--fm-border` divider between rows and no radius"); the layout
// itself is read from `Food Manager.dc.html`'s Settings screen block
// (`showSettings`, lines ~77-118): each group is an uppercase eyebrow label
// (`12px`/`w700`/`1.2px` tracking/`colors.textMuted`, `margin:'0 0 12px
// 2px'`) followed by a `colors.surfaceCard`/`colors.border`-bordered,
// unrounded block of rows, with `margin-bottom:28px` before the next group.
// Same "no inventory entry, derive from the prototype + flag it" fallback
// `FmCategoryHeader`/`CollaboratorsSheet` used. Read 2026-08-15. Full
// extraction at `specs/008-design-system-component-library/extractions/
// SettingsScreen.md`.
//
// Translation decision: the prototype's Settings screen has NO description
// text under any eyebrow (confirmed by reading the block in full — only
// eyebrow + card, no third element). The pre-migration
// `lib/pages/settings_page.dart`'s own `_section(description: ...)` helper
// added explanatory copy under three of its five groups, predating spec
// 008. Kept as an optional [description] slot here (additive helper text,
// not contradicting the prototype's visuals, and removing working UX copy
// wasn't asked for) — flagged rather than silently invented as if it traced
// to the prototype.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';
import 'settings_row.dart';

/// Groups 3-5 [FmSettingsRow]s under an uppercase eyebrow label inside a
/// bordered, unrounded `colors.surfaceCard` block with a 1px
/// `colors.border` divider between rows (no divider before the first row).
/// See `specs/008-design-system-component-library/extractions/
/// SettingsScreen.md` for the full extraction.
class FmSettingsGroup extends StatelessWidget {
  const FmSettingsGroup({
    required this.eyebrow,
    required this.rows,
    this.description,
    super.key,
  });

  /// Group heading, e.g. "About", "Shared lists" — uppercased by this
  /// widget (matches `FmCategoryRow`'s own convention: plain-case in, caps
  /// out, since `text-transform` has no `TextStyle` equivalent).
  final String eyebrow;

  /// Optional helper copy shown between the eyebrow and the card — see file
  /// header for why this isn't sourced from the prototype.
  final String? description;

  /// The group's rows, in display order. A 1px divider is inserted between
  /// each pair automatically; individual rows never draw their own top
  /// border. Typed as `List<Widget>` rather than `List<FmSettingsRow>` so a
  /// caller can interleave the occasional non-row content that still needs
  /// to live inside the bordered card — e.g. the pre-migration Alexa
  /// section's plain instructional paragraph shown when no voice list is
  /// designated yet (`SettingsScreen.md` §8) — without inventing a second
  /// card-wrapper primitive for one paragraph. Every row-shaped entry
  /// should still be an [FmSettingsRow].
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          eyebrow.toUpperCase(),
          style: FmTypography.settingsEyebrow.copyWith(color: colors.textMuted),
        ),
        if (description != null) ...<Widget>[
          const SizedBox(height: FmSpacing.settingsEyebrowGap),
          Text(
            description!,
            style: FmTypography.settingsGroupDescription
                .copyWith(color: colors.textMuted),
          ),
        ],
        const SizedBox(height: FmSpacing.settingsEyebrowGap),
        Container(
          key: const Key('fm-settings-group-card'),
          decoration: BoxDecoration(
            color: colors.surfaceCard,
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(FmRadius.none),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: <Widget>[
              for (int i = 0; i < rows.length; i++) ...<Widget>[
                if (i > 0)
                  Container(
                    key: Key('fm-settings-group-divider-$i'),
                    height: FmBorderWidth.divider,
                    color: colors.border,
                  ),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}
