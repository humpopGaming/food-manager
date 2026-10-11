import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// "Who is signed in" caches must never be restored onto a fresh install (the session token lives
/// in the Keystore, which is not restored), in either the cloud backup or a device transfer.
void main() {
  final String xml = File('android/app/src/main/res/xml/data_extraction_rules.xml').readAsStringSync();

  for (final String file in <String>['voice_link_status.json', 'signed_in_account.json', 'membership_cache.json']) {
    test('$file is excluded from cloud backup and device transfer', () {
      final RegExp exclude = RegExp('<exclude domain="root" path="app_flutter/${RegExp.escape(file)}"');
      expect(exclude.allMatches(xml).length, 2, reason: '$file must be excluded in both sections');
    });
  }
}
