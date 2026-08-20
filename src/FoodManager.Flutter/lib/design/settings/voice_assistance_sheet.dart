// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `<!-- VOICE ASSISTANCE SHEET -->` block (lines 694-719). Full extraction
// at `specs/008-design-system-component-library/extractions/
// PickerAndVoiceAssistance.md` §1b, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - Same title+Done+description+rounded-card shell as
//   `FmSettingsOptionPickerSheet` (`onDone` left null, own header drawn) —
//   but this sheet's card holds a single *navigational* row (label +
//   status stacked, chevron), not a selectable option list, so it is not
//   built on that generic component.
// - Only one provider (Amazon Alexa) is modeled — the prototype's
//   "Available voice assistants" copy is plural/aspirational but never
//   actually shows more than one row anywhere observed. A multi-provider
//   list model was not invented (YAGNI); see the extraction spec §5.
// - The Alexa row's status text is always muted (`colors.textMuted`),
//   unlike the detail page's own color-coded status — confirmed against
//   the prototype's row only interpolating `{{ alexaStatusLabel }}` with a
//   fixed color, never `{{ alexaStatusColor }}`.
// - Tapping the row pops this sheet (matching `openVoiceDetail`'s
//   `voiceSheetOpen: false`) and invokes [onOpenDetail] — the caller is
//   responsible for pushing the detail page after the sheet closes, same
//   "page owns navigation, component owns presentation" convention as
//   every other sheet in this library.
library;

import 'package:flutter/material.dart';

import '../overlays/bottom_sheet_shell.dart';
import '../tokens/colors.dart';
import '../tokens/typography.dart';

/// The "Voice assistance" sheet: a single navigational row for Amazon
/// Alexa, showing its current status and opening the detail page on tap.
/// See `specs/008-design-system-component-library/extractions/
/// PickerAndVoiceAssistance.md` §1b for the full anatomy/behavior
/// extraction.
class FmVoiceAssistanceSheet extends StatelessWidget {
  const FmVoiceAssistanceSheet({
    required this.alexaStatusLabel,
    required this.onOpenAlexaDetail,
    super.key,
  });

  /// e.g. "Enabled"/"Disabled" — shown as muted text under "Amazon Alexa".
  final String alexaStatusLabel;

  /// Invoked after this sheet has popped itself; the caller pushes the
  /// voice-assistant detail page (see file header).
  final VoidCallback onOpenAlexaDetail;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return FmBottomSheet(
      key: const Key('fm-voice-assistance-sheet'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Voice assistance',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.textHi,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                GestureDetector(
                  key: const Key('fm-voice-assistance-done'),
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Text(
                    'Done',
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.green,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Available voice assistants.',
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 13,
                height: 1.5,
                color: colors.textMuted,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: Container(
              decoration: BoxDecoration(
                color: colors.canvas,
                border: Border.all(color: colors.border),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('fm-voice-assistance-alexa-row'),
                  onTap: () {
                    Navigator.of(context).maybePop();
                    onOpenAlexaDetail();
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                'Amazon Alexa',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: FmTypography.bodyFontFamily,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                alexaStatusLabel,
                                key: const Key('fm-voice-assistance-alexa-status'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: FmTypography.bodyFontFamily,
                                  fontSize: 13,
                                  color: colors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          key: const Key('fm-voice-assistance-chevron'),
                          width: 18,
                          height: 18,
                          child: CustomPaint(painter: _ChevronPainter(color: colors.textMuted)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// `M9 18l6-6-6-6`, 24x24 viewBox, `stroke-width:1.8` — same path as
/// `FmSettingsRow`'s chevron glyph, duplicated per this project's
/// established per-file `CustomPainter` convention.
class _ChevronPainter extends CustomPainter {
  const _ChevronPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Path path = Path()
      ..moveTo(size.width * (9 / 24), size.height * (18 / 24))
      ..lineTo(size.width * (15 / 24), size.height * (12 / 24))
      ..lineTo(size.width * (9 / 24), size.height * (6 / 24));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) => oldDelegate.color != color;
}
