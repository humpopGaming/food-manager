// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `<!-- VOICE ASSISTANT DETAIL -->` block (lines 120-148) and its
// `alexaStatusLabel`/`alexaStatusColor`/`alexaToggleBtnLabel`/
// `alexaToggleBtnStyle`/`toggleAlexaEnabled` state (lines 2184-2188, 1678).
// Full extraction at `specs/008-design-system-component-library/
// extractions/PickerAndVoiceAssistance.md` §1c/§5, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - This is the page's *body content* only — no `Scaffold`/`FmTopNavBar`,
//   matching every other design-system element that composes into a real
//   page rather than being one (see `lib/pages/voice_assistant_detail_page.
//   dart`, which supplies those).
// - Status/toggle are driven by real caller-supplied state
//   ([statusEnabled]/[busy]/[onToggle]), not the prototype's fake local
//   `alexaEnabled` boolean — the real app has no such single flag (see the
//   extraction spec §5 for the full real-vs-prototype data mapping). The
//   caller decides what "enabled" and "toggle" mean against the real
//   `GoogleSignInService`/`HouseholdRepository` surface.
// - Toggle button fill/text colors: filled `colors.yellow` +
//   `colors.checkGlyph` text for the "enable" affordance (the same
//   yellow-fill-button-text precedent `FmJoinSharedListSheet._joinButton`
//   already established), outlined/transparent + `colors.red` text for
//   "disable" — re-checked explicitly against this build-out's known
//   "small text on a green fill" bug class: not applicable, this button is
//   never green.
// - [instructions] defaults to the prototype's 4 verbatim Alexa-skill setup
//   steps (real, provider-specific static copy) but is overridable, so a
//   future multi-provider need wouldn't require forking this widget
//   (YAGNI-compliant: no multi-provider model built now, just a seam).
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/typography.dart';

/// The prototype's verbatim 4-step "How to use it" copy for Amazon Alexa —
/// see file header.
const List<String> kDefaultAlexaInstructions = <String>[
  'Open the Alexa app and enable the "Food Manager" skill from the skills store.',
  'Link your Food Manager account when prompted, then choose the shopping list Alexa should use.',
  'Say "Alexa, add milk to my shopping list" to add an item hands-free.',
  'Say "Alexa, what\'s on my shopping list" to hear everything you\'ve added.',
];

/// Body content for the voice-assistant ("Amazon Alexa") detail page:
/// status row, "How to use it" instructions card, and a toggle button. See
/// `specs/008-design-system-component-library/extractions/
/// PickerAndVoiceAssistance.md` §1c for the full anatomy/behavior
/// extraction.
class FmVoiceAssistantDetail extends StatelessWidget {
  const FmVoiceAssistantDetail({
    required this.statusLabel,
    required this.statusEnabled,
    required this.toggleLabel,
    required this.toggleIsEnableAction,
    this.onToggle,
    this.busy = false,
    this.instructions = kDefaultAlexaInstructions,
    super.key,
  });

  /// e.g. "Enabled"/"Disabled", shown uppercase.
  final String statusLabel;

  /// True colors [statusLabel] `colors.green`; false uses `colors.textMuted`.
  final bool statusEnabled;

  /// The toggle button's own label, e.g. "Enable Amazon Alexa" /
  /// "Disable Amazon Alexa" — caller-owned copy, not derived here.
  final String toggleLabel;

  /// True renders the filled-yellow "enable" affordance; false renders the
  /// outlined-red "disable" affordance (see file header).
  final bool toggleIsEnableAction;

  /// `null` renders the button visually but inert (matches [busy]'s
  /// no-op-tap convention from `SettingsPage`'s existing Alexa rows).
  final VoidCallback? onToggle;

  /// While true, the toggle button is shown but does not respond to taps —
  /// a real-app-only state (no prototype equivalent, since its toggle is
  /// synchronous) for the real sign-in/disconnect network calls.
  final bool busy;

  final List<String> instructions;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Expanded(
                child: Text(
                  'Status',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  statusLabel.toUpperCase(),
                  key: const Key('fm-voice-assistant-detail-status'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: statusEnabled ? colors.green : colors.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            'HOW TO USE IT',
            style: FmTypography.settingsEyebrow.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 12),
          Container(
            key: const Key('fm-voice-assistant-detail-instructions'),
            decoration: BoxDecoration(
              color: colors.surfaceCard,
              border: Border.all(color: colors.border),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: <Widget>[
                for (int i = 0; i < instructions.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      border: i < instructions.length - 1
                          ? Border(bottom: BorderSide(color: colors.border))
                          : null,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: 18,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontFamily: FmTypography.numberFontFamily,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: colors.yellow,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            instructions[i],
                            style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 14,
                              height: 1.55,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          _ToggleButton(
            label: toggleLabel,
            isEnableAction: toggleIsEnableAction,
            busy: busy,
            onTap: onToggle,
          ),
        ],
      ),
    );
  }
}

class _ToggleButton extends StatelessWidget {
  const _ToggleButton({
    required this.label,
    required this.isEnableAction,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final bool isEnableAction;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final Color bg = isEnableAction ? colors.yellow : Colors.transparent;
    // `textOnAccent`, not `checkGlyph`: this is a running-text button
    // label, not icon-scale content, so it needs WCAG's 4.5:1 small-text
    // bar rather than checkGlyph's icon-tuned 3:1 — checkGlyph's
    // light-theme value (white) measured ~3.25:1 against light-theme
    // `colors.yellow` and failed it (critic finding, 2026-08-15; the same
    // mistake, on green instead of yellow, was already caught once for
    // `FmChip`/`FmToast` — see `FmColorScheme.textOnAccent`'s doc comment).
    final Color fg = isEnableAction ? colors.textOnAccent : colors.red;
    return Material(
      key: const Key('fm-voice-assistant-detail-toggle'),
      color: bg,
      shape: StadiumBorder(
        side: isEnableAction ? BorderSide.none : BorderSide(color: colors.border),
      ),
      child: InkWell(
        customBorder: StadiumBorder(
          side: isEnableAction ? BorderSide.none : BorderSide(color: colors.border),
        ),
        onTap: busy ? null : onTap,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          child: busy
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                )
              : Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
        ),
      ),
    );
  }
}
