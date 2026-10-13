import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/web_auth_client.dart';

void main() {
  group('Pkce', () {
    test('the verifier is URL-safe and within the RFC 7636 length range', () {
      final Pkce pkce = Pkce.generate();

      expect(pkce.verifier.length, inInclusiveRange(43, 128));
      expect(pkce.verifier, matches(RegExp(r'^[A-Za-z0-9\-._~]+$')));
    });

    test('the challenge is base64url(sha256(verifier)) without padding (S256)', () {
      final Pkce pkce = Pkce.generate();

      final String expected = base64Url.encode(sha256.convert(ascii.encode(pkce.verifier)).bytes).replaceAll('=', '');
      expect(pkce.challenge, expected);
      expect(pkce.challenge, isNot(contains('=')));
      expect(pkce.challenge.length, 43);
    });

    test('matches the RFC 7636 appendix B test vector', () {
      final Pkce pkce = Pkce.fromVerifier('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk');

      expect(pkce.challenge, 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
    });

    test('each call makes a fresh verifier, and a seeded Random is reproducible', () {
      expect(Pkce.generate().verifier, isNot(Pkce.generate().verifier));
      expect(Pkce.generate(Random(1)).verifier, Pkce.generate(Random(1)).verifier);
    });
  });

  group('WebAuthCallback.parse', () {
    test('reads the handoff from the app callback', () {
      final WebAuthCallback cb = WebAuthCallback.parse('com.humpopgaming.foodmanager.auth://callback?handoff=abc-123');

      expect(cb.handoff, 'abc-123');
      expect(cb.error, isNull);
    });

    test('reads an error, and treats anything unusable as failed', () {
      expect(WebAuthCallback.parse('com.humpopgaming.foodmanager.auth://callback?error=cancelled').error, 'cancelled');
      expect(WebAuthCallback.parse('com.humpopgaming.foodmanager.auth://callback').error, 'failed');
      expect(WebAuthCallback.parse('not a url at all ::').error, 'failed');
    });
  });

  group('RealWebAuthClient', () {
    test('a user-cancelled browser tab becomes WebAuthCancelledException', () async {
      final WebAuthClient client = RealWebAuthClient(
        authenticate: ({required String url, required String callbackUrlScheme}) async =>
            throw PlatformException(code: 'CANCELED', message: 'User canceled login'),
      );

      await expectLater(
        client.authenticate(url: Uri.parse('https://x/start'), callbackScheme: 'com.humpopgaming.foodmanager.auth'),
        throwsA(isA<WebAuthCancelledException>()),
      );
    });

    test('passes the URL and scheme through and returns the callback URL', () async {
      String? seenUrl;
      String? seenScheme;
      final WebAuthClient client = RealWebAuthClient(
        authenticate: ({required String url, required String callbackUrlScheme}) async {
          seenUrl = url;
          seenScheme = callbackUrlScheme;
          return 'com.humpopgaming.foodmanager.auth://callback?handoff=h';
        },
      );

      final String result =
          await client.authenticate(url: Uri.parse('https://x/start?a=1'), callbackScheme: 'com.humpopgaming.foodmanager.auth');

      expect(seenUrl, 'https://x/start?a=1');
      expect(seenScheme, 'com.humpopgaming.foodmanager.auth');
      expect(result, 'com.humpopgaming.foodmanager.auth://callback?handoff=h');
    });

    test('another platform failure is rethrown, not swallowed as a cancel', () async {
      final WebAuthClient client = RealWebAuthClient(
        authenticate: ({required String url, required String callbackUrlScheme}) async =>
            throw PlatformException(code: 'BROKEN', message: 'no browser'),
      );

      await expectLater(
        client.authenticate(url: Uri.parse('https://x'), callbackScheme: 's'),
        throwsA(isA<PlatformException>()),
      );
    });
  });
}
