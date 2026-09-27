import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/feedback_service.dart';

const FeedbackContext _context = FeedbackContext(
  appVersion: '0.1.013',
  buildNumber: '8',
  deviceModel: 'Pixel 8 Pro',
  osVersion: 'Android 15',
);

void main() {
  group('FeedbackService.buildUri', () {
    test('targets the feedback address with the fixed subject', () {
      final Uri uri = FeedbackService().buildUri(_context);

      expect(uri.scheme, 'mailto');
      expect(uri.path, 'humpop.gaming@gmail.com');
      expect(Uri.decodeComponent(uri.query), contains('subject=Food Manager feedback'));
    });

    test('body carries app version, build, device and OS — and a blank area to write in', () {
      final Uri uri = FeedbackService().buildUri(_context);
      final String body = Uri.splitQueryString(uri.query.replaceAll('+', '%2B'))['body']!;

      expect(body, contains('App version: 0.1.013 (8)'));
      expect(body, contains('Device: Pixel 8 Pro'));
      expect(body, contains('Android: Android 15'));
      // The tester's own message goes above the diagnostics block.
      expect(body.trimLeft().startsWith('---'), isFalse);
    });

    test('encodes spaces as %20 (some mail apps show "+" literally)', () {
      final Uri uri = FeedbackService().buildUri(_context);

      expect(uri.query, isNot(contains('+')));
      expect(uri.query, contains('Food%20Manager%20feedback'));
    });

    test('adds nothing beyond the diagnostics and the hint line (no list content, e-mail or ids)', () {
      final Uri uri = FeedbackService().buildUri(_context);
      final String body = Uri.splitQueryString(uri.query)['body']!;
      final Iterable<String> lines = body.split('\n').where((String l) => l.contains(':'));

      // App version, Device, Android + the "write above" hint — nothing else.
      expect(lines.length, 4);
    });
  });

  group('FeedbackService.send', () {
    test('launches the mailto URI and reports success', () async {
      Uri? launched;
      final FeedbackService service = FeedbackService(
        launch: (Uri uri) async {
          launched = uri;
          return true;
        },
        loadContext: () async => _context,
      );

      expect(await service.send(), isTrue);
      expect(launched?.scheme, 'mailto');
    });

    test('returns false (does not throw) when no mail app can handle it', () async {
      final FeedbackService service = FeedbackService(
        launch: (Uri uri) async => false,
        loadContext: () async => _context,
      );

      expect(await service.send(), isFalse);
    });

    test('returns false (does not throw) when the platform launch throws', () async {
      final FeedbackService service = FeedbackService(
        launch: (Uri uri) async => throw PlatformException(code: 'ACTIVITY_NOT_FOUND'),
        loadContext: () async => _context,
      );

      expect(await service.send(), isFalse);
    });

    test('still launches, with unknown diagnostics, when device info cannot be read', () async {
      Uri? launched;
      final FeedbackService service = FeedbackService(
        launch: (Uri uri) async {
          launched = uri;
          return true;
        },
        loadContext: () async => throw StateError('no platform channel'),
      );

      expect(await service.send(), isTrue);
      expect(Uri.decodeComponent(launched!.query), contains('unknown'));
    });
  });
}
