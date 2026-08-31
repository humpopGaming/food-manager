import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api_config.dart';

/// Seam between [AlexaLinkService] and `url_launcher`, so tests inject a fake
/// launcher instead of driving real `ACTION_VIEW` intents (same injectable-seam
/// shape as `GoogleAuthClient`).
abstract class UrlLauncher {
  Future<bool> launch(Uri url);
}

class _RealUrlLauncher implements UrlLauncher {
  const _RealUrlLauncher();

  @override
  Future<bool> launch(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);
}

/// One mint of the values a connect attempt needs: an opaque nonce (OAuth `state`) and a PKCE
/// verifier/challenge pair (contracts/app-to-app-linking.md).
class ConnectAttemptSecrets {
  const ConnectAttemptSecrets({required this.nonce, required this.codeVerifier, required this.codeChallenge});

  final String nonce;
  final String codeVerifier;
  final String codeChallenge;
}

/// Why the primary App-to-App hand-off could not proceed (contracts/app-to-app-linking.md).
enum LaunchOutcome { launched, noAlexaApp, launchFailed }

/// Builds and launches the Amazon App-to-App authorize URL (contracts/app-to-app-linking.md).
/// A page never builds this URL (constitution Principle II).
class AlexaLinkService {
  AlexaLinkService({
    UrlLauncher? launcher,
    Random? random,
    String authorizeBase = 'https://alexa.amazon.com/spa/skill-account-linking-consent',
    String clientId = alexaSkillClientId,
    String skillStage = alexaSkillStage,
    String redirectUri = alexaRedirectUri,
    String skillAsin = alexaSkillAsin,
  })  : _launcher = launcher ?? const _RealUrlLauncher(),
        _random = random ?? Random.secure(),
        _authorizeBase = authorizeBase,
        _clientId = clientId,
        _skillStage = skillStage,
        _redirectUri = redirectUri,
        _skillAsin = skillAsin;

  final UrlLauncher _launcher;
  final Random _random;
  final String _authorizeBase;
  final String _clientId;
  final String _skillStage;
  final String _redirectUri;
  final String _skillAsin;

  /// The public skill-store listing (fallback wizard, research.md §6).
  Uri get skillStoreUrl => Uri.parse('https://skills-store.amazon.co.uk/deeplink/dp/$_skillAsin');

  Future<LaunchOutcome> launchSkillStore() => launchAuthorize(skillStoreUrl);

  /// 256-bit base64url nonce + a 43-char base64url PKCE verifier and its S256 challenge.
  ConnectAttemptSecrets mintSecrets() {
    final String nonce = _base64Url(_randomBytes(32));
    final String verifier = _base64Url(_randomBytes(32));
    final String challenge = _base64Url(sha256.convert(ascii.encode(verifier)).bytes);
    return ConnectAttemptSecrets(nonce: nonce, codeVerifier: verifier, codeChallenge: challenge);
  }

  /// The exact authorize URL for [secrets]. [loginHint] is included **only** when the user is
  /// already signed in (FR-015) — omitted when anonymous.
  Uri buildAuthorizeUrl(ConnectAttemptSecrets secrets, {String? loginHint}) {
    return Uri.parse(_authorizeBase).replace(queryParameters: <String, String>{
      'fragment': 'skill-account-linking-consent',
      'client_id': _clientId,
      'scope': 'alexa::skills:account_linking',
      'skill_stage': _skillStage,
      'response_type': 'code',
      'redirect_uri': _redirectUri,
      'state': secrets.nonce,
      'code_challenge': secrets.codeChallenge,
      'code_challenge_method': 'S256',
      if (loginHint != null && loginHint.isNotEmpty) 'login_hint': loginHint,
    });
  }

  /// Launches the hand-off. Deliberately **does not** pre-gate on `canLaunchUrl`: under Android
  /// 11+ package visibility that call answers `false` for an `https://` URL unless the manifest
  /// declares a matching `<queries><intent>`, which silently forced every user onto the hidden
  /// fallback wizard. The launch attempt itself is the only reliable signal — a `false` result
  /// means nothing could handle the intent (`noAlexaApp`), a throw means the launch itself broke
  /// (`launchFailed`). Neither is thrown out, so the flow never dead-ends (FR-017).
  Future<LaunchOutcome> launchAuthorize(Uri authorizeUrl) async {
    try {
      final bool ok = await _launcher.launch(authorizeUrl);
      return ok ? LaunchOutcome.launched : LaunchOutcome.noAlexaApp;
    } catch (_) {
      return LaunchOutcome.launchFailed;
    }
  }

  List<int> _randomBytes(int n) => List<int>.generate(n, (_) => _random.nextInt(256));

  static String _base64Url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
}
