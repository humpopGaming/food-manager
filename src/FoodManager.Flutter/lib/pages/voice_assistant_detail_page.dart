import 'package:flutter/material.dart';

import '../design/design.dart';

/// The "Amazon Alexa" detail page, reached from `SettingsPage`'s Alexa
/// section via `FmVoiceAssistanceSheet`. Rendering is delegated to the
/// design-system `FmVoiceAssistantDetail` (spec 008, `specs/008-design-
/// system-component-library/extractions/PickerAndVoiceAssistance.md`) —
/// this page only supplies `FmTopNavBar` chrome and wires
/// [statusEnabled]/[busy]/[onToggle] through from the caller's already-real
/// `GoogleSignInService`/`HouseholdRepository` state (see the extraction
/// spec §5 for the full real-vs-prototype status/toggle mapping).
class VoiceAssistantDetailPage extends StatelessWidget {
  const VoiceAssistantDetailPage({
    required this.statusEnabled,
    required this.busy,
    required this.onToggle,
    super.key,
  });

  /// True when the signed-in Google account currently has an Alexa OAuth
  /// link (`VoiceLinkStatus.alexaLinked`).
  final bool statusEnabled;

  /// True while a sign-in/disconnect network call is in flight.
  final bool busy;

  /// Signs in (if not yet linked) or disconnects Alexa (if linked) — the
  /// caller decides which, based on [statusEnabled]. See the extraction
  /// spec §5's "Flagged translation gap" for why this only performs half
  /// of the real linking flow.
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            FmTopNavBar(
              title: 'Amazon Alexa',
              showBackButton: true,
              onBack: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: SingleChildScrollView(
                child: FmVoiceAssistantDetail(
                  statusLabel: statusEnabled ? 'Enabled' : 'Disabled',
                  statusEnabled: statusEnabled,
                  toggleLabel: statusEnabled
                      ? 'Disable Amazon Alexa'
                      : 'Enable Amazon Alexa',
                  toggleIsEnableAction: !statusEnabled,
                  busy: busy,
                  onToggle: onToggle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
