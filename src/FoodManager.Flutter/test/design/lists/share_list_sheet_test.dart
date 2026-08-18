import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';

Future<void> _open(
  WidgetTester tester, {
  required Future<String> Function(String name) generateCode,
  void Function(String label, String code)? onShareText,
  void Function(String label, String code)? onShareWhatsApp,
  void Function(String code)? onCopyCode,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: FmAppTheme.dark(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: ElevatedButton(
              onPressed: () => showFmBottomSheet<void>(
                context,
                builder: (_) => FmShareListSheet(
                  generateCode: generateCode,
                  onShareText: onShareText,
                  onShareWhatsApp: onShareWhatsApp,
                  onCopyCode: onCopyCode,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('FmShareListSheet — placeholder vs revealed code', () {
    testWidgets('shows placeholder dashes before a code is generated', (tester) async {
      await _open(tester, generateCode: (String name) async => '12345');

      expect(find.text('– – – – –'), findsOneWidget);
      expect(find.byKey(const Key('fm-share-list-share-row')), findsNothing);
    });

    testWidgets('generating a code reveals it and shows the share-via row', (tester) async {
      await _open(tester, generateCode: (String name) async => '48213');

      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Priya');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();

      expect(find.text('48213'), findsOneWidget);
      expect(find.text('– – – – –'), findsNothing);
      expect(find.byKey(const Key('fm-share-list-share-row')), findsOneWidget);
      expect(find.byKey(const Key('fm-share-list-share-text')), findsOneWidget);
      expect(find.byKey(const Key('fm-share-list-share-whatsapp')), findsOneWidget);
      expect(find.byKey(const Key('fm-share-list-copy')), findsOneWidget);
      expect(find.text('Copy text'), findsOneWidget);
    });

    testWidgets('generate button is disabled until the name field is non-empty', (tester) async {
      bool called = false;
      await _open(
        tester,
        generateCode: (String name) async {
          called = true;
          return '11111';
        },
      );

      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();

      expect(called, isFalse);
      expect(find.text('– – – – –'), findsOneWidget);
    });

    testWidgets('name field becomes read-only once a code is generated', (tester) async {
      await _open(tester, generateCode: (String name) async => '55555');

      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Priya');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();

      final TextField field = tester.widget<TextField>(find.byKey(const Key('fm-share-list-name-field')));
      expect(field.readOnly, isTrue);
    });
  });

  group('FmShareListSheet — share-via actions', () {
    Future<void> openWithCode(WidgetTester tester, {
      void Function(String label, String code)? onShareText,
      void Function(String label, String code)? onShareWhatsApp,
      void Function(String code)? onCopyCode,
    }) async {
      await _open(
        tester,
        generateCode: (String name) async => '90210',
        onShareText: onShareText,
        onShareWhatsApp: onShareWhatsApp,
        onCopyCode: onCopyCode,
      );
      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Priya');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();
    }

    testWidgets('tapping Text invokes onShareText with the label and code', (tester) async {
      String? capturedLabel;
      String? capturedCode;
      await openWithCode(
        tester,
        onShareText: (String label, String code) {
          capturedLabel = label;
          capturedCode = code;
        },
      );

      await tester.tap(find.byKey(const Key('fm-share-list-share-text')));
      await tester.pumpAndSettle();

      expect(capturedLabel, 'Text');
      expect(capturedCode, '90210');
    });

    testWidgets('tapping WhatsApp invokes onShareWhatsApp with the label and code', (tester) async {
      String? capturedLabel;
      String? capturedCode;
      await openWithCode(
        tester,
        onShareWhatsApp: (String label, String code) {
          capturedLabel = label;
          capturedCode = code;
        },
      );

      await tester.tap(find.byKey(const Key('fm-share-list-share-whatsapp')));
      await tester.pumpAndSettle();

      expect(capturedLabel, 'WhatsApp');
      expect(capturedCode, '90210');
    });

    testWidgets('tapping Copy text invokes onCopyCode and shows a Copied confirmation', (tester) async {
      String? copied;
      await openWithCode(
        tester,
        onCopyCode: (String code) => copied = code,
      );

      await tester.tap(find.byKey(const Key('fm-share-list-copy')));
      await tester.pumpAndSettle();

      expect(copied, '90210');
      expect(find.text('Copied'), findsOneWidget);
    });
  });

  group('FmShareListSheet — loading/failure', () {
    testWidgets('shows a loading state while generateCode is pending', (tester) async {
      final Completer<String> completer = Completer<String>();
      await _open(tester, generateCode: (String name) => completer.future);

      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Priya');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete('22222');
      await tester.pumpAndSettle();
      expect(find.text('22222'), findsOneWidget);
    });

    testWidgets('shows an error and a retry action when generateCode throws', (tester) async {
      int attempts = 0;
      await _open(
        tester,
        generateCode: (String name) async {
          attempts++;
          if (attempts == 1) {
            throw Exception('network down');
          }
          return '33333';
        },
      );

      await tester.enterText(find.byKey(const Key('fm-share-list-name-field')), 'Priya');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm-share-list-generate')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-share-list-retry')), findsOneWidget);
      expect(find.text('– – – – –'), findsNothing);

      await tester.tap(find.byKey(const Key('fm-share-list-retry')));
      await tester.pumpAndSettle();

      expect(find.text('33333'), findsOneWidget);
    });
  });

  group('FmShareListSheet — dismissal', () {
    testWidgets('Done closes the sheet', (tester) async {
      await _open(tester, generateCode: (String name) async => '12345');

      expect(find.byKey(const Key('fm-share-list-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('fm-share-list-done')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm-share-list-sheet')), findsNothing);
    });
  });
}
