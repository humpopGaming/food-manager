
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/pages/linked_sign_in_methods_page.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/session_token_store.dart';

import '../test_support.dart';

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _FakeApi extends AuthApi {
  _FakeApi() : super(baseUrl: 'http://127.0.0.1:1');

  List<SignInMethodInfo> methods = const <SignInMethodInfo>[
    SignInMethodInfo(id: 'm1', provider: 'email', email: 'a@example.com'),
  ];
  Object? listError;
  Completer<void>? listGate;
  Object? removeError;
  int listCalls = 0;
  final List<String> removed = <String>[];

  @override
  Future<List<SignInMethodInfo>> listMethods({required String sessionToken}) async {
    listCalls++;
    final Completer<void>? gate = listGate;
    if (gate != null) await gate.future;
    final Object? error = listError;
    if (error != null) throw error;
    return methods;
  }

  @override
  Future<void> removeMethod({required String sessionToken, required String provider, required String methodId}) async {
    final Object? error = removeError;
    if (error != null) throw error;
    removed.add(methodId);
    methods = methods.where((SignInMethodInfo m) => m.id != methodId).toList();
  }

  Object? mergeError;
  int mergeCalls = 0;

  @override
  Future<List<SignInMethodInfo>> merge({required String sessionToken, required String mergeTicket}) async {
    mergeCalls++;
    final Object? error = mergeError;
    if (error != null) throw error;
    methods = const <SignInMethodInfo>[
      SignInMethodInfo(id: 'm1', provider: 'email', email: 'a@example.com'),
      SignInMethodInfo(id: 'm9', provider: 'email', email: 'y@example.com'),
    ];
    return methods;
  }

  @override
  Future<SignInResult> emailVerify({required String email, required String code, required String deviceId}) async =>
      SignInResult(sessionToken: 'tok', account: SignedInAccount(email: 'a@example.com', methods: methods));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeApi api;
  late _MemSecure secure;
  late AuthService service;
  late List<String> reports;

  const SignInMethodInfo emailA = SignInMethodInfo(id: 'm1', provider: 'email', email: 'a@example.com');
  const SignInMethodInfo amazon = SignInMethodInfo(id: 'm2', provider: 'amazon');

  setUp(() async {
    await createTempDocumentsDir();
    api = _FakeApi();
    secure = _MemSecure();
    reports = <String>[];
    service = AuthService(
      api: api,
      sessionTokenStore: SessionTokenStore(store: secure),
      accountStore: InMemorySignedInAccountStore(),
      deviceId: () async => 'device-1',
      onError: (Object e, StackTrace? s, String area) => reports.add('$area:${e.runtimeType}'),
    );
  });

  /// Signs in (real file I/O for the cache) and opens the page with the methods the server holds.
  Future<void> openPage(WidgetTester tester, {List<SignInMethodInfo>? methods, VoidCallback? onChanged}) async {
    if (methods != null) api.methods = methods;
    await service.verifyEmailCode('a@example.com', '123456');
    api.listCalls = 0;
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      home: LinkedSignInMethodsPage(authService: service, onChanged: onChanged),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('lists every method as "Provider · address", or just the provider when there is no address', (tester) async {
    await openPage(tester, methods: <SignInMethodInfo>[emailA, amazon]);

    expect(find.text('Email · a@example.com'), findsOneWidget);
    expect(find.text('Amazon'), findsOneWidget);
    expect(api.listCalls, 1, reason: 'refreshes from the server on open');
  });

  testWidgets('the only method cannot be removed, and says why', (tester) async {
    await openPage(tester);

    expect(find.text('Your only sign-in method. Delete your account to remove it.'), findsOneWidget);
    final TextButton remove = tester.widget<TextButton>(find.byKey(const Key('linked-method-remove-0')));
    expect(remove.onPressed, isNull);
  });

  testWidgets('with two methods both can be removed, and the explanation is gone', (tester) async {
    await openPage(tester, methods: <SignInMethodInfo>[emailA, amazon]);

    expect(find.text('Your only sign-in method. Delete your account to remove it.'), findsNothing);
    expect(tester.widget<TextButton>(find.byKey(const Key('linked-method-remove-0'))).onPressed, isNotNull);
    expect(tester.widget<TextButton>(find.byKey(const Key('linked-method-remove-1'))).onPressed, isNotNull);
  });

  testWidgets('Remove asks first; Cancel changes nothing', (tester) async {
    await openPage(tester, methods: <SignInMethodInfo>[emailA, amazon]);

    await tester.tap(find.byKey(const Key('linked-method-remove-1')));
    await tester.pumpAndSettle();
    expect(find.text('Remove sign-in method?'), findsOneWidget);
    expect(find.textContaining('Amazon'), findsWidgets);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Amazon'), findsOneWidget);
    expect(api.removed, isEmpty);
  });

  testWidgets('confirming removes it from the server and the list, and tells the caller', (tester) async {
    int changed = 0;
    await openPage(tester, methods: <SignInMethodInfo>[emailA, amazon], onChanged: () => changed++);

    await tester.tap(find.byKey(const Key('linked-method-remove-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('linked-method-remove-confirm')));
    await tester.pumpAndSettle();

    expect(api.removed, <String>['m2']);
    expect(find.text('Amazon'), findsNothing);
    expect(find.text('Email · a@example.com'), findsOneWidget);
    expect(find.text('Your only sign-in method. Delete your account to remove it.'), findsOneWidget);
    expect(changed, 1);
  });

  testWidgets('if the server says it is the last method (our list was stale), the page explains', (tester) async {
    await openPage(tester, methods: <SignInMethodInfo>[emailA, amazon]);
    api.removeError = const AuthLastMethodException();

    await tester.tap(find.byKey(const Key('linked-method-remove-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('linked-method-remove-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('This is your only sign-in method, so it can\'t be removed.'), findsOneWidget);
    expect(find.text('Amazon'), findsOneWidget);
  });

  testWidgets('offline on open keeps the last known list, says so, and Retry tries again', (tester) async {
    await service.verifyEmailCode('a@example.com', '123456');
    api.listError = const AuthOfflineException();
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: FmAppTheme.light(), home: LinkedSignInMethodsPage(authService: service)));
    await tester.pumpAndSettle();

    expect(find.text('Email · a@example.com'), findsOneWidget, reason: 'cached list still shown');
    expect(find.text('No connection. Showing your last known list.'), findsOneWidget);
    expect(find.byKey(const Key('linked-methods-retry')), findsOneWidget);
    expect(reports, isEmpty);

    api.listError = null;
    api.methods = <SignInMethodInfo>[emailA, amazon];
    await tester.tap(find.byKey(const Key('linked-methods-retry')));
    await tester.pumpAndSettle();

    expect(find.text('Amazon'), findsOneWidget);
    expect(find.text('No connection. Showing your last known list.'), findsNothing);
  });

  testWidgets('removing while offline says so and keeps the method', (tester) async {
    await openPage(tester, methods: <SignInMethodInfo>[emailA, amazon]);
    api.removeError = const AuthOfflineException();

    await tester.tap(find.byKey(const Key('linked-method-remove-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('linked-method-remove-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('No connection. Removing a sign-in method needs the internet.'), findsOneWidget);
    expect(find.text('Amazon'), findsOneWidget);
  });

  testWidgets('a busy server says so, is not reported, and Remove is offered again after the Retry-After', (tester) async {
    await openPage(tester, methods: <SignInMethodInfo>[emailA, amazon]);
    api.removeError = const AuthBusyException(retryAfterSeconds: 2);

    await tester.tap(find.byKey(const Key('linked-method-remove-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('linked-method-remove-confirm')));
    await tester.pump();
    await tester.pump();

    expect(find.text('Busy right now. Try again in a moment.'), findsOneWidget);
    expect(find.text('Something went wrong. Try again.'), findsNothing);
    expect(reports, isEmpty);
    expect(tester.widget<TextButton>(find.byKey(const Key('linked-method-remove-1'))).onPressed, isNull);

    await tester.pump(const Duration(seconds: 3));
    expect(tester.widget<TextButton>(find.byKey(const Key('linked-method-remove-1'))).onPressed, isNotNull);

    api.removeError = null;
    await tester.tap(find.byKey(const Key('linked-method-remove-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('linked-method-remove-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Amazon'), findsNothing);
  });

  testWidgets('"Add a sign-in method" opens the sign-in page in add mode', (tester) async {
    await openPage(tester);

    await tester.tap(find.byKey(const Key('linked-methods-add')));
    await tester.pumpAndSettle();

    expect(find.text('Add a sign-in method'), findsWidgets);
    expect(find.byKey(const Key('sign-in-email')), findsOneWidget);
    expect(find.byKey(const Key('sign-in-amazon')), findsOneWidget);
  });

  testWidgets('adding a method refreshes the list and tells the caller', (tester) async {
    int changed = 0;
    await openPage(tester, onChanged: () => changed++);
    api.methods = <SignInMethodInfo>[emailA, amazon];

    // Drive the add flow's success the way SignInPage reports it: pop(true).
    await tester.tap(find.byKey(const Key('linked-methods-add')));
    await tester.pumpAndSettle();
    final NavigatorState navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.pop(true);
    await tester.pumpAndSettle();

    expect(find.text('Amazon'), findsOneWidget);
    expect(changed, 1);
  });

  testWidgets('a method that belongs to another account opens the merge confirmation; confirming merges and refreshes', (tester) async {
    int changed = 0;
    await openPage(tester, onChanged: () => changed++);

    await tester.tap(find.byKey(const Key('linked-methods-add')));
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator).first).pop(const MergeOffer(ticket: 't-1', otherEmail: 'y@example.com'));
    await tester.pumpAndSettle();

    expect(find.text('This sign-in belongs to another Food Manager account'), findsOneWidget);
    expect(api.mergeCalls, 0, reason: 'nothing merges until the user confirms');

    await tester.tap(find.byKey(const Key('merge-confirm')));
    await tester.pumpAndSettle();

    expect(api.mergeCalls, 1);
    expect(find.text('Email · y@example.com'), findsOneWidget);
    expect(changed, 1);
  });

  testWidgets('cancelling the merge confirmation leaves the account as it was', (tester) async {
    int changed = 0;
    await openPage(tester, onChanged: () => changed++);

    await tester.tap(find.byKey(const Key('linked-methods-add')));
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator).first).pop(const MergeOffer(ticket: 't-1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(api.mergeCalls, 0);
    expect(changed, 0);
    expect(find.text('Email · a@example.com'), findsOneWidget);
    expect(find.text('This sign-in belongs to another Food Manager account'), findsNothing);
  });

  testWidgets('while the list refreshes on a slow connection: shows an "Updating" row, and Add still works', (tester) async {
    await service.verifyEmailCode('a@example.com', '123456');
    api.listGate = Completer<void>();
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: FmAppTheme.light(), home: LinkedSignInMethodsPage(authService: service)));
    await tester.pump();

    expect(find.text('Updating…'), findsOneWidget);
    expect(find.byKey(const Key('linked-methods-refreshing')), findsOneWidget);
    // Cached list is shown at once and Add is not blocked by the background refresh (the device
    // suite taps it straight after the cached row appears).
    expect(find.text('Email · a@example.com'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('linked-methods-add'))).onPressed, isNotNull);

    api.listGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Updating…'), findsNothing);
  });

  testWidgets('the "Updating" row reserves its space, so nothing moves when it appears or goes', (tester) async {
    await service.verifyEmailCode('a@example.com', '123456');
    api.listGate = Completer<void>();
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: FmAppTheme.light(), home: LinkedSignInMethodsPage(authService: service)));
    await tester.pump();
    expect(find.byKey(const Key('linked-methods-refreshing')), findsOneWidget);
    final Offset addWhileUpdating = tester.getTopLeft(find.byKey(const Key('linked-methods-add')));

    api.listGate!.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('linked-methods-refreshing')), findsNothing);
    expect(tester.getTopLeft(find.byKey(const Key('linked-methods-add'))), addWhileUpdating);
  });

  testWidgets('at 200% text size the "Updating" row shows its whole text, and still reserves its space', (tester) async {
    await service.verifyEmailCode('a@example.com', '123456');
    api.listGate = Completer<void>();
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: FmAppTheme.light(),
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
        child: child!,
      ),
      home: LinkedSignInMethodsPage(authService: service),
    ));
    await tester.pump();

    final Object? ex = tester.takeException(); expect(ex, isNull, reason: "$ex");
    expect(find.text('Updating…'), findsOneWidget);
    final Rect text = tester.getRect(find.text('Updating…'));
    final Rect slot = tester.getRect(find.byKey(const Key('linked-methods-slot')));
    expect(slot.height, greaterThan(34), reason: 'the slot grows with the text instead of clipping it');
    expect(text.top, greaterThanOrEqualTo(slot.top));
    expect(text.bottom, lessThanOrEqualTo(slot.bottom));
    final Offset addWhileUpdating = tester.getTopLeft(find.byKey(const Key('linked-methods-add')));

    api.listGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Updating…'), findsNothing);
    expect(tester.getTopLeft(find.byKey(const Key('linked-methods-add'))), addWhileUpdating);
  });

  testWidgets('the "Updating" spinner is hidden from screen readers; the live-region text announces it', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await service.verifyEmailCode('a@example.com', '123456');
    api.listGate = Completer<void>();
    await tester.pumpWidget(MaterialApp(theme: FmAppTheme.light(), home: LinkedSignInMethodsPage(authService: service)));
    await tester.pump();

    expect(
      find.ancestor(of: find.byType(CircularProgressIndicator), matching: find.byType(ExcludeSemantics)),
      findsWidgets,
    );
    expect(find.bySemanticsLabel('Updating…'), findsOneWidget);
    api.listGate!.complete();
    await tester.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('each Remove button says which method it removes', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await openPage(tester, methods: <SignInMethodInfo>[emailA, amazon]);

    expect(find.bySemanticsLabel('Remove Email, a@example.com'), findsOneWidget);
    expect(find.bySemanticsLabel('Remove Amazon'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a long address wraps in full at a large text scale', (tester) async {
    await openPage(tester, methods: <SignInMethodInfo>[
      const SignInMethodInfo(id: 'm1', provider: 'email', email: 'a.very.long.address.that.keeps.going@subdomain.example.com'),
      amazon,
    ]);
    final Text label = tester.widget<Text>(find.byKey(const Key('linked-method-label-0')));
    expect(label.maxLines, isNull);
    expect(label.overflow, isNot(TextOverflow.ellipsis));
  });

  testWidgets('meets the accessibility guidelines', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await openPage(tester, methods: <SignInMethodInfo>[emailA, amazon]);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
