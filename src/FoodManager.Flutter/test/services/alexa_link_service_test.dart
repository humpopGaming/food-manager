import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/alexa_link_service.dart';

class _FakeLauncher implements UrlLauncher {
  _FakeLauncher({this.can = true, this.launchResult = true, this.throwOnLaunch = false});
  bool can;
  bool launchResult;
  bool throwOnLaunch;
  Uri? launched;

  @override
  Future<bool> canLaunch(Uri url) async => can;

  @override
  Future<bool> launch(Uri url) async {
    if (throwOnLaunch) throw Exception('no activity found');
    launched = url;
    return launchResult;
  }
}

void main() {
  AlexaLinkService make({_FakeLauncher? launcher}) => AlexaLinkService(
        launcher: launcher ?? _FakeLauncher(),
        random: Random(42),
        clientId: 'skill-client-1',
        skillStage: 'development',
        redirectUri: 'https://api.example.com/alexa/linked',
      );

  group('authorize URL', () {
    test('has the exact base and parameter set with a valid PKCE challenge', () {
      final service = make();
      final secrets = service.mintSecrets();
      final url = service.buildAuthorizeUrl(secrets);

      expect(url.origin + url.path, 'https://alexa.amazon.com/spa/skill-account-linking-consent');
      final q = url.queryParameters;
      expect(q['fragment'], 'skill-account-linking-consent');
      expect(q['client_id'], 'skill-client-1');
      expect(q['scope'], 'alexa::skills:account_linking');
      expect(q['skill_stage'], 'development');
      expect(q['response_type'], 'code');
      expect(q['redirect_uri'], 'https://api.example.com/alexa/linked');
      expect(q['state'], secrets.nonce);
      expect(q['code_challenge'], secrets.codeChallenge);
      expect(q['code_challenge_method'], 'S256');
      expect(q.containsKey('login_hint'), isFalse);
    });

    test('nonce is 256-bit base64url and challenge == S256(verifier)', () {
      final secrets = make().mintSecrets();

      expect(base64Url.decode(base64.normalize(secrets.nonce)).length, 32);
      final expected = base64Url.encode(sha256.convert(ascii.encode(secrets.codeVerifier)).bytes).replaceAll('=', '');
      expect(secrets.codeChallenge, expected);
    });

    test('login_hint is present only when signed in', () {
      final service = make();
      final secrets = service.mintSecrets();

      expect(service.buildAuthorizeUrl(secrets, loginHint: 'alice@example.com').queryParameters['login_hint'],
          'alice@example.com');
      expect(service.buildAuthorizeUrl(secrets, loginHint: null).queryParameters.containsKey('login_hint'), isFalse);
      expect(service.buildAuthorizeUrl(secrets, loginHint: '').queryParameters.containsKey('login_hint'), isFalse);
    });
  });

  group('launch behaviour', () {
    test('canLaunch == false signals no Alexa app rather than throwing', () async {
      final launcher = _FakeLauncher(can: false);
      final service = make(launcher: launcher);

      final outcome = await service.launchAuthorize(Uri.parse('https://alexa.amazon.com/x'));

      expect(outcome, LaunchOutcome.noAlexaApp);
    });

    test('a launch exception is caught and signals launchFailed', () async {
      final launcher = _FakeLauncher(throwOnLaunch: true);
      final service = make(launcher: launcher);

      final outcome = await service.launchAuthorize(Uri.parse('https://alexa.amazon.com/x'));

      expect(outcome, LaunchOutcome.launchFailed);
    });

    test('a successful launch reports launched', () async {
      final launcher = _FakeLauncher();
      final service = make(launcher: launcher);

      final outcome = await service.launchAuthorize(Uri.parse('https://alexa.amazon.com/x'));

      expect(outcome, LaunchOutcome.launched);
      expect(launcher.launched, isNotNull);
    });
  });
}
