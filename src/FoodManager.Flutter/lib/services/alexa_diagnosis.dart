import 'package:package_info_plus/package_info_plus.dart';

import 'analytics_service.dart' show ConnectFailureReason;

/// The short code a user can copy from "Still stuck?" and send to support. It says which card was
/// showing and which build, and when — nothing else: no account, address, token, list or item.
class DiagnosticsCode {
  const DiagnosticsCode._();

  /// `FM-<reason letters>-<version>-<build>-<yyMMddHHmm in UTC>`, e.g. `FM-RL-0.1.023-9-2610191530`.
  static String build({
    required String letter,
    required String version,
    required String build,
    required DateTime now,
  }) {
    final DateTime utc = now.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    final String stamp = '${two(utc.year % 100)}${two(utc.month)}${two(utc.day)}${two(utc.hour)}${two(utc.minute)}';
    return 'FM-$letter-$version-$build-$stamp';
  }

  /// The code for the running build. A build that cannot be read gives `unknown`: the code is a
  /// nicety for support and must never get in the user's way.
  static Future<String> forCurrentBuild(String letter, {DateTime? now}) async {
    String version = 'unknown';
    String build = 'unknown';
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) version = info.version;
      if (info.buildNumber.isNotEmpty) build = info.buildNumber;
    } catch (_) {
      /* keep 'unknown' */
    }
    return DiagnosticsCode.build(letter: letter, version: version, build: build, now: now ?? DateTime.now());
  }
}

/// Which diagnosis card the Alexa help page shows.
enum AlexaDiagnosisKind { howItWorks, notLinked, relinkInAlexa, signInFailed, network, server }

/// What a card's buttons do. The page maps these to behaviour.
enum AlexaDiagnosisAction { checkAgain, addSignInMethod }

/// One diagnosis-first card on the Alexa help page: what is wrong, what to do next, and one
/// primary action. Pure data, chosen by [forReason].
///
/// Every string that names a screen or button in the Alexa app lives in this file, so the wording
/// that goes stale when Amazon changes the app is re-verified in one place (RELEASE-CHECKLIST.md).
class AlexaDiagnosis {
  const AlexaDiagnosis({
    required this.kind,
    required this.headline,
    required this.codeLetter,
    this.steps = const <String>[],
    this.note,
    this.primaryAction,
    this.secondaryAction,
  });

  final AlexaDiagnosisKind kind;
  final String headline;

  /// Numbered steps; empty for cards where there is nothing for the user to do.
  final List<String> steps;

  /// A sentence under the headline when there are no steps.
  final String? note;

  final AlexaDiagnosisAction? primaryAction;
  final AlexaDiagnosisAction? secondaryAction;

  /// The two-letter reason in the diagnostics code.
  final String codeLetter;

  static const String _generalMethod = 'the method you use in Food Manager';

  // Not "Settings > Link Account": Alexa only offers that once it has been refused with the old
  // link, and shows "Linked" (not tappable) until then. Disabling and re-enabling always leads to
  // the sign-in page (checked on a Pixel 8 Pro, 2026-10-15).
  static const String _openSkill =
      'Open the Alexa app, go to More > Skills & Games > Your Skills, and open Food Manager.';
  static const String _comeBack = 'Come back here. Food Manager will notice when Alexa is linked.';

  /// The card for [reason] (null = the page was opened without a failed check).
  ///
  /// A failed check seen while [isOffline] always gets the no-connection card, whatever the
  /// reason: the user can do nothing in Alexa about it. [methodNames] are the display names of the
  /// sign-in methods on this account ("Amazon", "Google"); empty when not known.
  static AlexaDiagnosis forReason(
    ConnectFailureReason? reason, {
    List<String> methodNames = const <String>[],
    bool isOffline = false,
  }) {
    if (reason == null) return _howItWorks;
    if (isOffline) return _network;
    final String methods = methodNames.isEmpty ? _generalMethod : methodNames.join(' or ');
    switch (reason) {
      case ConnectFailureReason.notLinked:
        return AlexaDiagnosis(
          kind: AlexaDiagnosisKind.notLinked,
          headline: "Alexa isn't linked yet",
          steps: <String>[
            _openSkill,
            'Tap Enable to Use.',
            methodNames.isEmpty
                ? 'Sign in with $_generalMethod.'
                : 'Sign in with $methods, the same method you use in Food Manager.',
            _comeBack,
          ],
          primaryAction: AlexaDiagnosisAction.checkAgain,
          secondaryAction: AlexaDiagnosisAction.addSignInMethod,
          codeLetter: 'NL',
        );
      case ConnectFailureReason.relinkInAlexa:
        return AlexaDiagnosis(
          kind: AlexaDiagnosisKind.relinkInAlexa,
          headline: "Alexa still thinks it's connected",
          steps: <String>[
            _openSkill,
            'Tap Disable Skill, then Enable to Use.',
            'Sign in with $methods.',
            _comeBack,
          ],
          primaryAction: AlexaDiagnosisAction.checkAgain,
          codeLetter: 'RL',
        );
      case ConnectFailureReason.signInFailed:
        return const AlexaDiagnosis(
          kind: AlexaDiagnosisKind.signInFailed,
          headline: "We couldn't confirm your sign-in",
          steps: <String>[
            'Tap Check again.',
            'If it keeps happening, sign out and back in from Settings.',
          ],
          primaryAction: AlexaDiagnosisAction.checkAgain,
          codeLetter: 'SI',
        );
      case ConnectFailureReason.network:
        return _network;
      case ConnectFailureReason.server:
        return const AlexaDiagnosis(
          kind: AlexaDiagnosisKind.server,
          headline: 'A problem on our side, not yours',
          note: 'Food Manager had a problem checking your connection. This is not caused by anything you did. '
              'Try again in a moment.',
          primaryAction: AlexaDiagnosisAction.checkAgain,
          codeLetter: 'SV',
        );
    }
  }

  static const AlexaDiagnosis _network = AlexaDiagnosis(
    kind: AlexaDiagnosisKind.network,
    headline: 'No connection right now',
    note: "Food Manager will check again by itself when you're back online.",
    primaryAction: AlexaDiagnosisAction.checkAgain,
    codeLetter: 'NW',
  );

  static const AlexaDiagnosis _howItWorks = AlexaDiagnosis(
    kind: AlexaDiagnosisKind.howItWorks,
    headline: 'How connecting works',
    steps: <String>[
      _openSkill,
      'Tap Enable to Use and sign in with the same method you use in Food Manager (Amazon, Google, Microsoft or email).',
      'Come back to Food Manager and tap Check connection.',
    ],
    codeLetter: 'GN',
  );
}
