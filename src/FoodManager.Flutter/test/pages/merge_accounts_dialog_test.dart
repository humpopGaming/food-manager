import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/pages/merge_accounts_dialog.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/session_token_store.dart';

import '../test_support.dart';

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{'alexa_session_token': 'tok'};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _FakeApi extends AuthApi {
  _FakeApi() : super(baseUrl: 'http://127.0.0.1:1');
  Object? mergeError;
  Completer<void>? mergeGate;
  int mergeCalls = 0;
  String? ticket;

  @override
  Future<List<SignInMethodInfo>> merge({required String sessionToken, required String mergeTicket}) async {
    mergeCalls++;
    ticket = mergeTicket;
    final Completer<void>? gate = mergeGate;
    if (gate != null) await gate.future;
    final Object? error = mergeError;
    if (error != null) throw error;
    return const <SignInMethodInfo>[
      SignInMethodInfo(id: 'm1', provider: 'email', email: 'x@example.com'),
      SignInMethodInfo(id: 'm2', provider: 'amazon', email: 'y@example.com'),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeApi api;
  late AuthService service;
  Object? dialogResult = 'unset';

  setUp(() async {
    await createTempDocumentsDir();
    api = _FakeApi();
    dialogResult = 'unset';
    service = AuthService(
      api: api,
      sessionTokenStore: SessionTokenStore(store: _MemSecure()),
      accountStore: InMemorySignedInAccountStore(),
      deviceId: () async => 'device-1',
    );
  });

  Future<void> openDialog(WidgetTester tester, MergeOffer offer) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const Key('open'),
              onPressed: () async => dialogResult = await showMergeAccountsDialog(context, service, offer),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
  }

  const MergeOffer plain = MergeOffer(ticket: 't-1', otherEmail: 'y@example.com', otherProviders: <String>['amazon', 'google']);

  testWidgets('says the sign-in belongs to another account and offers Merge accounts or Cancel', (tester) async {
    await openDialog(tester, plain);

    expect(find.text('This sign-in belongs to another Food Manager account'), findsOneWidget);
    expect(find.byKey(const Key('merge-confirm')), findsOneWidget);
    expect(find.text('Merge accounts'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('lists what moves to this account', (tester) async {
    await openDialog(tester, plain);

    expect(find.textContaining('y@example.com'), findsWidgets);
    expect(find.textContaining('Amazon'), findsWidgets);
    expect(find.textContaining('Google'), findsWidgets);
    expect(find.textContaining('sign-in methods'), findsWidgets);
    expect(find.textContaining('signed in'), findsWidgets);
  });

  testWidgets('when only the other account has Alexa and a voice list, they move to this account', (tester) async {
    await openDialog(
        tester, const MergeOffer(ticket: 't', otherProviders: <String>['amazon'], otherAlexaLinked: true, otherHasVoiceList: true));

    expect(find.textContaining('Alexa link moves'), findsOneWidget);
    expect(find.textContaining('voice list moves'), findsOneWidget);
    expect(find.textContaining('this account\'s Alexa link and voice list are kept'), findsNothing);
  });

  testWidgets('when both accounts have Alexa or a voice list, it says this account\'s are kept, before you commit', (tester) async {
    await openDialog(
        tester,
        const MergeOffer(
            ticket: 't',
            otherProviders: <String>['amazon'],
            otherAlexaLinked: true,
            otherHasVoiceList: true,
            currentAlexaLinked: true,
            currentHasVoiceList: true));

    expect(find.textContaining("This account's Alexa link and voice list are kept"), findsOneWidget);
    expect(find.textContaining('Alexa link moves'), findsNothing);
    expect(api.mergeCalls, 0, reason: 'nothing happens until Merge accounts is tapped');
  });

  testWidgets('the "this account wins" notice leads the list of what moves', (tester) async {
    await openDialog(
        tester,
        const MergeOffer(
            ticket: 't',
            otherProviders: <String>['amazon'],
            otherAlexaLinked: true,
            currentAlexaLinked: true));

    final double notice = tester.getTopLeft(find.textContaining("This account's Alexa link and voice list are kept")).dy;
    final double firstMove = tester.getTopLeft(find.textContaining('All of its sign-in methods')).dy;
    expect(notice, lessThan(firstMove));
  });

  testWidgets('uses the CONTEXT.md term Shopping Lists', (tester) async {
    await openDialog(tester, plain);

    expect(find.textContaining('Your Shopping Lists stay on this device'), findsOneWidget);
    expect(find.textContaining('Your lists'), findsNothing);
  });

  testWidgets('with no verified address it names the provider instead', (tester) async {
    await openDialog(tester, const MergeOffer(ticket: 't', otherProviders: <String>['microsoft']));

    expect(find.textContaining('Merge the Microsoft account'), findsOneWidget);
    expect(find.textContaining('the other account'), findsNothing);
  });

  testWidgets('while merging, the progress spinner is announced', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    api.mergeGate = Completer<void>();
    await openDialog(tester, plain);

    await tester.tap(find.byKey(const Key('merge-confirm')));
    await tester.pump();

    expect(find.bySemanticsLabel('Merging accounts…'), findsOneWidget);
    api.mergeGate!.complete();
    await tester.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('Cancel changes nothing', (tester) async {
    await openDialog(tester, plain);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(dialogResult, isFalse);
    expect(api.mergeCalls, 0);
    expect(find.text('This sign-in belongs to another Food Manager account'), findsNothing);
  });

  testWidgets('Merge accounts confirms the ticket, closes with true', (tester) async {
    await openDialog(tester, plain);

    await tester.tap(find.byKey(const Key('merge-confirm')));
    await tester.pumpAndSettle();

    expect(api.ticket, 't-1');
    expect(dialogResult, isTrue);
    expect(find.text('This sign-in belongs to another Food Manager account'), findsNothing);
  });

  testWidgets('offline shows a message and Retry, and the dialog stays open', (tester) async {
    api.mergeError = const AuthOfflineException();
    await openDialog(tester, plain);

    await tester.tap(find.byKey(const Key('merge-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('No connection. Merging needs the internet.'), findsOneWidget);
    expect(find.byKey(const Key('merge-retry')), findsOneWidget);
    expect(find.text('This sign-in belongs to another Food Manager account'), findsOneWidget);
    expect(dialogResult, 'unset');

    api.mergeError = null;
    await tester.tap(find.byKey(const Key('merge-retry')));
    await tester.pumpAndSettle();

    expect(dialogResult, isTrue);
  });

  testWidgets('an expired confirmation explains how to start again', (tester) async {
    api.mergeError = const AuthTicketException();
    await openDialog(tester, plain);

    await tester.tap(find.byKey(const Key('merge-confirm')));
    await tester.pumpAndSettle();

    expect(find.textContaining('expired'), findsOneWidget);
    expect(find.textContaining('add the sign-in method again'), findsOneWidget);
    expect(find.byKey(const Key('merge-confirm')), findsNothing);
  });

  testWidgets('meets the accessibility guidelines', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await openDialog(tester, plain);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
