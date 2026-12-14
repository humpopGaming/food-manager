import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/invite_link_service.dart';

// Open-testing feedback: sharing a bare code was clunky. A shared invite now carries a link that
// opens the app on the join sheet (or, when the app is missing, the Play Store, with the code
// carried through the install as the Play install referrer).
void main() {
  group('the shared message', () {
    test('carries a link to the join page and the code itself', () {
      expect(inviteLinkFor('04217'), 'https://foodmanager.online/join/04217');
      final String message = inviteShareMessage('04217');
      expect(message, contains('https://foodmanager.online/join/04217'));
      expect(message, contains('04217'));
    });
  });

  group('inviteCodeFromUri', () {
    test('reads the code from a join link', () {
      expect(inviteCodeFromUri(Uri.parse('https://foodmanager.online/join/04217')), '04217');
      expect(inviteCodeFromUri(Uri.parse('https://www.foodmanager.online/join/04217/')), '04217');
    });

    test('ignores other hosts, other paths and malformed codes', () {
      expect(inviteCodeFromUri(Uri.parse('https://evil.example/join/04217')), isNull);
      expect(inviteCodeFromUri(Uri.parse('https://foodmanager.online/privacy')), isNull);
      expect(inviteCodeFromUri(Uri.parse('https://foodmanager.online/join/12')), isNull);
      expect(inviteCodeFromUri(Uri.parse('https://foodmanager.online/join/abcde')), isNull);
      expect(inviteCodeFromUri(Uri.parse('http://foodmanager.online/join/04217')), isNull);
    });
  });

  group('inviteCodeFromReferrer', () {
    test('reads the code the join page put in the Play Store link', () {
      expect(inviteCodeFromReferrer('invite=04217'), '04217');
      expect(inviteCodeFromReferrer('utm_source=share&invite=04217'), '04217');
    });

    test('ignores an organic install or a malformed code', () {
      expect(inviteCodeFromReferrer(null), isNull);
      expect(inviteCodeFromReferrer('utm_source=google-play&utm_medium=organic'), isNull);
      expect(inviteCodeFromReferrer('invite=xx'), isNull);
    });
  });

  group('InviteLinkService', () {
    late StreamController<Uri> links;
    late bool referrerChecked;
    late int referrerReads;

    InviteLinkService build({Uri? initial, String? referrer, Object? referrerError}) {
      referrerReads = 0;
      return InviteLinkService(
        sources: InviteLinkSources(
          initialLink: () async => initial,
          linkStream: () => links.stream,
          installReferrer: () async {
            referrerReads++;
            if (referrerError != null) throw referrerError;
            return referrer;
          },
          referrerChecked: () async => referrerChecked,
          markReferrerChecked: () async => referrerChecked = true,
        ),
      );
    }

    setUp(() {
      links = StreamController<Uri>.broadcast();
      referrerChecked = false;
    });

    tearDown(() => links.close());

    test('the link that opened the app becomes the pending code', () async {
      final InviteLinkService service = build(initial: Uri.parse('https://foodmanager.online/join/04217'));
      await service.start();
      expect(service.pendingCode.value, '04217');
    });

    test('a link that arrives while the app is running becomes the pending code', () async {
      final InviteLinkService service = build();
      await service.start();
      links.add(Uri.parse('https://foodmanager.online/join/55555'));
      await Future<void>.delayed(Duration.zero);
      expect(service.pendingCode.value, '55555');
    });

    test('on the first launch after installing from a join link, the referrer code is used once',
        () async {
      final InviteLinkService first = build(referrer: 'invite=04217');
      await first.start();
      expect(first.pendingCode.value, '04217');
      expect(referrerChecked, isTrue);

      final InviteLinkService second = build(referrer: 'invite=04217');
      await second.start();
      expect(second.pendingCode.value, isNull);
      expect(referrerReads, 0);
    });

    test('a failing referrer lookup is quiet and not retried', () async {
      final InviteLinkService service = build(referrerError: Exception('no Play Store'));
      await service.start();
      expect(service.pendingCode.value, isNull);
      expect(referrerChecked, isTrue);
    });

    test('consume clears the pending code', () async {
      final InviteLinkService service = build(initial: Uri.parse('https://foodmanager.online/join/04217'));
      await service.start();
      expect(service.consume(), '04217');
      expect(service.pendingCode.value, isNull);
    });
  });
}
