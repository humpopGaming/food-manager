import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:food_manager/services/alexa_diagnosis.dart';
import 'package:food_manager/services/analytics_service.dart';

String _allText(AlexaDiagnosis d) => <String>[d.headline, ...d.steps, if (d.note != null) d.note!].join('\n');

void main() {
  group('DiagnosticsCode', () {
    test('has the exact format FM-<reason>-<version>-<build>-<yyMMddHHmm UTC>', () {
      final String code = DiagnosticsCode.build(
        letter: 'RL',
        version: '0.1.023',
        build: '9',
        now: DateTime.utc(2026, 10, 19, 15, 30, 59),
      );

      expect(code, 'FM-RL-0.1.023-9-2610191530');
    });

    test('is in UTC whatever zone the clock is in', () {
      final String code = DiagnosticsCode.build(
        letter: 'NW',
        version: '0.1.023',
        build: '124',
        now: DateTime.parse('2026-10-19T17:30:00+02:00'),
      );

      expect(code, endsWith('-2610191530'));
    });

    test('every reason has a letter and the code carries only reason, version, build and time', () {
      final RegExp shape = RegExp(r'^FM-[A-Z]{2}-[A-Za-z0-9.]+-[A-Za-z0-9]+-\d{10}$');
      for (final ConnectFailureReason? r in <ConnectFailureReason?>[null, ...ConnectFailureReason.values]) {
        final AlexaDiagnosis d = AlexaDiagnosis.forReason(r, methodNames: <String>['Amazon', 'person@example.com']);
        final String code = DiagnosticsCode.build(
            letter: d.codeLetter, version: '0.1.023', build: '9', now: DateTime.utc(2026, 10, 19, 15, 30));

        expect(code, matches(shape), reason: '$r');
        for (final String secret in <String>['person', 'example.com', 'Amazon', 'token', 'Groceries']) {
          expect(code, isNot(contains(secret)));
        }
      }
    });

    test('the current build is read from the app package, falling back to "unknown"', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      expect(await DiagnosticsCode.forCurrentBuild('SV', now: DateTime.utc(2026, 10, 19, 15, 30)),
          'FM-SV-unknown-unknown-2610191530');

      PackageInfo.setMockInitialValues(
        appName: 'Food Manager',
        packageName: 'com.humpopgaming.foodmanager',
        version: '0.1.023',
        buildNumber: '9',
        buildSignature: '',
      );
      expect(await DiagnosticsCode.forCurrentBuild('SV', now: DateTime.utc(2026, 10, 19, 15, 30)),
          'FM-SV-0.1.023-9-2610191530');
    });
  });

  group('AlexaDiagnosis.forReason', () {
    test('notLinked: enable the skill, sign in with the same method, check again, add a method', () {
      final AlexaDiagnosis d = AlexaDiagnosis.forReason(ConnectFailureReason.notLinked, methodNames: <String>['Amazon']);

      expect(d.kind, AlexaDiagnosisKind.notLinked);
      expect(d.headline, "Alexa isn't linked yet");
      expect(d.steps.length, inInclusiveRange(2, 4));
      expect(d.steps.join('\n'), contains('Enable to Use'));
      expect(d.steps.join('\n'), contains('Sign in with Amazon'));
      expect(d.primaryAction, AlexaDiagnosisAction.checkAgain);
      expect(d.secondaryAction, AlexaDiagnosisAction.addSignInMethod);
      expect(d.codeLetter, 'NL');
    });

    test('relinkInAlexa: disable then enable, sign in with the named method(s)', () {
      final AlexaDiagnosis d =
          AlexaDiagnosis.forReason(ConnectFailureReason.relinkInAlexa, methodNames: <String>['Amazon', 'Google']);

      expect(d.kind, AlexaDiagnosisKind.relinkInAlexa);
      expect(d.headline, "Alexa still thinks it's connected");
      expect(d.steps.length, inInclusiveRange(2, 4));
      expect(d.steps.join('\n'), contains('Disable Skill, then Enable to Use'));
      expect(d.steps.join('\n'), contains('Sign in with Amazon or Google'));
      expect(d.primaryAction, AlexaDiagnosisAction.checkAgain);
      expect(d.secondaryAction, isNull);
      expect(d.codeLetter, 'RL');
    });

    test('unknown sign-in methods fall back to a general phrase', () {
      for (final ConnectFailureReason r in <ConnectFailureReason>[
        ConnectFailureReason.notLinked,
        ConnectFailureReason.relinkInAlexa,
      ]) {
        final AlexaDiagnosis d = AlexaDiagnosis.forReason(r);
        expect(d.steps.join('\n'), contains('the method you use in Food Manager'));
      }
    });

    test('signInFailed: asks to check again and, if it persists, sign in again', () {
      final AlexaDiagnosis d = AlexaDiagnosis.forReason(ConnectFailureReason.signInFailed);

      expect(d.kind, AlexaDiagnosisKind.signInFailed);
      expect(d.steps.length, inInclusiveRange(2, 4));
      expect(d.primaryAction, AlexaDiagnosisAction.checkAgain);
      expect(d.codeLetter, 'SI');
    });

    test('network and server have no steps and never mention Alexa or signing in', () {
      for (final (ConnectFailureReason r, AlexaDiagnosisKind k, String letter) in <(ConnectFailureReason, AlexaDiagnosisKind, String)>[
        (ConnectFailureReason.network, AlexaDiagnosisKind.network, 'NW'),
        (ConnectFailureReason.server, AlexaDiagnosisKind.server, 'SV'),
      ]) {
        final AlexaDiagnosis d = AlexaDiagnosis.forReason(r, methodNames: <String>['Amazon']);
        expect(d.kind, k);
        expect(d.steps, isEmpty);
        expect(d.primaryAction, AlexaDiagnosisAction.checkAgain);
        expect(d.secondaryAction, isNull);
        expect(d.codeLetter, letter);
        expect(_allText(d), isNot(contains('Alexa')));
        expect(_allText(d).toLowerCase(), isNot(contains('sign in')));
        expect(_allText(d).toLowerCase(), isNot(contains('sign-in')));
      }
    });

    test('server copy says it is not the user\'s doing', () {
      final AlexaDiagnosis d = AlexaDiagnosis.forReason(ConnectFailureReason.server);
      expect(_allText(d), contains('not caused by anything you did'));
    });

    test('being offline replaces any failed-check card with the no-connection card', () {
      for (final ConnectFailureReason r in ConnectFailureReason.values) {
        final AlexaDiagnosis d = AlexaDiagnosis.forReason(r, isOffline: true);
        expect(d.kind, AlexaDiagnosisKind.network, reason: '$r');
      }
    });

    test('no failed check: the general "how connecting works" card, no actions', () {
      final AlexaDiagnosis d = AlexaDiagnosis.forReason(null, methodNames: <String>['Amazon'], isOffline: true);

      expect(d.kind, AlexaDiagnosisKind.howItWorks);
      expect(d.headline, 'How connecting works');
      expect(d.steps.length, inInclusiveRange(2, 4));
      expect(d.primaryAction, isNull);
      expect(d.secondaryAction, isNull);
      expect(d.codeLetter, 'GN');
    });

    test('every Alexa-app step names screens as the current Alexa app shows them', () {
      for (final ConnectFailureReason r in <ConnectFailureReason>[
        ConnectFailureReason.notLinked,
        ConnectFailureReason.relinkInAlexa,
      ]) {
        expect(AlexaDiagnosis.forReason(r).steps.first, contains('More > Skills & Games > Your Skills'));
      }
    });
  });
}
