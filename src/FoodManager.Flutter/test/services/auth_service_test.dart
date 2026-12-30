
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/signed_in_account_store.dart';
import 'package:food_manager/services/web_auth_client.dart';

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

class _FakeWebAuth implements WebAuthClient {
  String? callbackToReturn;
  Object? error;
  Uri? openedUrl;
  String? openedScheme;
  int opened = 0;

  @override
  Future<String> authenticate({required Uri url, required String callbackScheme}) async {
    opened++;
    openedUrl = url;
    openedScheme = callbackScheme;
    final Object? e = error;
    if (e != null) throw e;
    return callbackToReturn!;
  }
}

class _FakeGoogle implements GoogleAuthClient {
  _FakeGoogle();
  GoogleAccount? account;
  bool cancels = false;
  String? token = 'google-id-token';

  @override
  GoogleAccount? get currentAccount => account;
  @override
  Future<GoogleAccount?> signIn() async =>
      cancels ? null : account ??= const GoogleAccount(email: 'g@example.com', name: 'Gee');
  @override
  Future<void> signOut() async => account = null;
  @override
  Future<String?> idToken() async => account == null ? null : token;
  @override
  Future<GoogleAccount?> restoreSession() async => account;
}

class _FakeApi extends AuthApi {
  _FakeApi() : super(baseUrl: 'http://127.0.0.1:1');

  final List<String> startRequestIds = <String>[];
  Object? startError;
  Object? verifyError;
  int startCalls = 0;
  int verifyCalls = 0;
  Object? beginError;
  Object? redeemError;
  Object? googleError;
  Uri providerUrl = Uri.parse('https://login.example/authorize?state=s');
  String? beginProvider;
  String? beginChallenge;
  String? redeemedHandoff;
  String? redeemedVerifier;
  String? googleIdToken;
  int googleCalls = 0;
  Object? methodsError;
  List<SignInMethodInfo> serverMethods = const <SignInMethodInfo>[
    SignInMethodInfo(id: 'm1', provider: 'email', email: 'a@example.com'),
  ];
  int listCalls = 0;
  Object? removeError;
  String? removedId;
  String? removedProvider;
  Object? addError;
  AddMethodResult? addResult;
  String? addedVia;
  String? addedEmail;
  String? addedCode;
  Object? mergeError;
  String? mergedTicket;
  SignInResult verifyResult = const SignInResult(
    sessionToken: 'tok-1',
    created: true,
    account: SignedInAccount(
      email: 'a@example.com',
      methods: <SignInMethodInfo>[SignInMethodInfo(id: 'm1', provider: 'email', email: 'a@example.com')],
    ),
  );

  @override
  Future<List<SignInMethodInfo>> listMethods({required String sessionToken}) async {
    listCalls++;
    final Object? error = methodsError;
    if (error != null) throw error;
    return serverMethods;
  }

  @override
  Future<void> removeMethod({required String sessionToken, required String provider, required String methodId}) async {
    removedProvider = provider;
    removedId = methodId;
    final Object? error = removeError;
    if (error != null) throw error;
    serverMethods = serverMethods.where((SignInMethodInfo m) => m.id != methodId).toList();
  }

  AddMethodResult _added(String via) {
    addedVia = via;
    final Object? error = addError;
    if (error != null) throw error;
    return addResult ?? AddMethodResult.added(serverMethods);
  }

  @override
  Future<AddMethodResult> addEmailMethod({required String sessionToken, required String email, required String code}) async {
    addedEmail = email;
    addedCode = code;
    return _added('email');
  }

  @override
  Future<AddMethodResult> addGoogleMethod({required String sessionToken, required String idToken}) async => _added('google');

  @override
  Future<AddMethodResult> addWebMethod({required String sessionToken, required String handoff, required String codeVerifier}) async =>
      _added('web');

  @override
  Future<List<SignInMethodInfo>> merge({required String sessionToken, required String mergeTicket}) async {
    mergedTicket = mergeTicket;
    final Object? error = mergeError;
    if (error != null) throw error;
    return serverMethods;
  }

  @override
  Future<Uri> beginWebSignIn(String provider, {required String codeChallenge}) async {
    beginProvider = provider;
    beginChallenge = codeChallenge;
    final Object? error = beginError;
    if (error != null) throw error;
    return providerUrl;
  }

  @override
  Future<SignInResult> redeemHandoff(
      {required String handoff, required String codeVerifier, required String deviceId}) async {
    redeemedHandoff = handoff;
    redeemedVerifier = codeVerifier;
    final Object? error = redeemError;
    if (error != null) throw error;
    return verifyResult;
  }

  @override
  Future<SignInResult> signInWithGoogle({required String idToken, required String deviceId}) async {
    googleCalls++;
    googleIdToken = idToken;
    final Object? error = googleError;
    if (error != null) throw error;
    return verifyResult;
  }

  @override
  Future<int> emailStart({required String email, required String requestId}) async {
    startCalls++;
    startRequestIds.add(requestId);
    final Object? error = startError;
    if (error != null) throw error;
    return 60;
  }

  @override
  Future<SignInResult> emailVerify({required String email, required String code, required String deviceId}) async {
    verifyCalls++;
    final Object? error = verifyError;
    if (error != null) throw error;
    return verifyResult;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeApi api;
  late _MemSecure secure;
  late DateTime now;
  late List<String> reports;
  late _FakeWebAuth webAuth;
  late _FakeGoogle google;
  late _MemSecure googleMarker;

  AuthService build() => AuthService(
        webAuthClient: webAuth,
        googleSignIn: GoogleSignInService(client: google, markerStore: googleMarker),
        api: api,
        sessionTokenStore: SessionTokenStore(store: secure),
        accountStore: SignedInAccountStore(),
        deviceId: () async => 'device-1',
        onError: (Object e, StackTrace? s, String area) => reports.add('$area:${e.runtimeType}'),
        now: () => now,
      );

  setUp(() async {
    await createTempDocumentsDir();
    api = _FakeApi();
    secure = _MemSecure();
    now = DateTime(2026, 10, 10, 10);
    reports = <String>[];
    webAuth = _FakeWebAuth();
    google = _FakeGoogle();
    // A user who explicitly signed in with Google on this install (the service only trusts Google then).
    googleMarker = _MemSecure()..values['google_explicit_sign_in'] = '1';
  });

  group('startEmailCode', () {
    test('succeeds, and a retry after a failed attempt reuses the same request id', () async {
      final AuthService service = build();
      api.startError = const AuthOfflineException();

      final AuthResult first = await service.startEmailCode('a@example.com');
      api.startError = null;
      final AuthResult retry = await service.startEmailCode('A@Example.com ');

      expect(first.failure, AuthFailure.offline);
      expect(retry.ok, isTrue);
      expect(api.startRequestIds, hasLength(2));
      expect(api.startRequestIds[0], api.startRequestIds[1]);
    });

    test('a resend after a successful send uses a fresh request id', () async {
      final AuthService service = build();
      await service.startEmailCode('a@example.com');
      now = now.add(const Duration(seconds: 61));

      final AuthResult resend = await service.startEmailCode('a@example.com');

      expect(resend.ok, isTrue);
      expect(api.startRequestIds[0], isNot(api.startRequestIds[1]));
    });

    test('is blocked client-side for 60 seconds after a send, without calling the server', () async {
      final AuthService service = build();
      await service.startEmailCode('a@example.com');
      now = now.add(const Duration(seconds: 20));

      final AuthResult tooSoon = await service.startEmailCode('a@example.com');

      expect(tooSoon.failure, AuthFailure.rateLimited);
      expect(tooSoon.retryAfterSeconds, 40);
      expect(api.startCalls, 1);
      expect(service.resendSecondsRemaining('a@example.com'), 40);
    });

    test('a spent daily wrong-guess budget maps to its own failure, not reported', () async {
      final AuthService service = build();
      api.verifyError = const AuthRateLimitedException(retryAfterSeconds: 40000, dailyLimit: true);

      final AuthResult result = await service.verifyEmailCode('a@example.com', '123456');

      expect(result.failure, AuthFailure.dailyLimit);
      expect(reports, isEmpty);
    });

    test('maps server limits, outages and bad addresses without reporting them', () async {
      final AuthService service = build();

      api.startError = const AuthRateLimitedException(retryAfterSeconds: 99);
      final AuthResult limited = await service.startEmailCode('a@example.com');
      api.startError = const AuthUnavailableException();
      final AuthResult unavailable = await service.startEmailCode('a@example.com');
      api.startError = const AuthApiException(statusCode: 400);
      final AuthResult invalid = await service.startEmailCode('a@example.com');

      expect(limited.failure, AuthFailure.rateLimited);
      expect(limited.retryAfterSeconds, 99);
      expect(unavailable.failure, AuthFailure.unavailable);
      expect(invalid.failure, AuthFailure.invalidAddress);
      expect(reports, isEmpty);
    });

    test('an email that could not be sent says so, instead of "not available"', () async {
      final AuthService service = build();
      api.startError = const AuthUnavailableException(error: 'send_failed');

      final AuthResult result = await service.startEmailCode('a@example.com');

      expect(result.failure, AuthFailure.sendFailed);
      expect(reports, isEmpty);
    });

    test('connectivity failures are not reported; unexpected ones are, with an auth.* area', () async {
      final AuthService service = build();

      api.startError = const AuthOfflineException();
      await service.startEmailCode('a@example.com');
      expect(reports, isEmpty);

      api.startError = const FormatException('bad body');
      final AuthResult failed = await service.startEmailCode('a@example.com');

      expect(failed.failure, AuthFailure.failed);
      expect(reports, <String>['auth.email_code:FormatException']);
    });
  });

  group('verifyEmailCode', () {
    test('stores the session token securely, caches the account and publishes it', () async {
      final AuthService service = build();

      final AuthResult result = await service.verifyEmailCode('a@example.com', '123456');

      expect(result.ok, isTrue);
      expect(secure.values.values, contains('tok-1'));
      expect(service.account.value!.email, 'a@example.com');
      // Cached for offline display, and the token is NOT in the cache.
      final SignedInAccount? cached = await SignedInAccountStore().read();
      expect(cached!.email, 'a@example.com');
      expect(cached.toJson().toString(), isNot(contains('tok-1')));
    });

    test('a wrong code reports attempts left; an expired one says so; neither is reported as an error', () async {
      final AuthService service = build();

      api.verifyError = const AuthCodeException(expired: false, attemptsLeft: 3);
      final AuthResult wrong = await service.verifyEmailCode('a@example.com', '000000');
      api.verifyError = const AuthCodeException(expired: true);
      final AuthResult expired = await service.verifyEmailCode('a@example.com', '000000');

      expect(wrong.failure, AuthFailure.codeMismatch);
      expect(wrong.attemptsLeft, 3);
      expect(expired.failure, AuthFailure.codeExpired);
      expect(service.account.value, isNull);
      expect(secure.values, isEmpty);
      expect(reports, isEmpty);
    });

    test('offline while verifying keeps the user signed out and does not report', () async {
      final AuthService service = build();
      api.verifyError = const AuthOfflineException();

      final AuthResult result = await service.verifyEmailCode('a@example.com', '123456');

      expect(result.failure, AuthFailure.offline);
      expect(reports, isEmpty);
    });
  });

  group('hydrate / signOut', () {
    test('hydrate restores the cached account before any network call', () async {
      await build().verifyEmailCode('a@example.com', '123456');

      final AuthService fresh = build();
      expect(fresh.account.value, isNull);
      await fresh.hydrate();

      expect(fresh.account.value!.email, 'a@example.com');
      expect(api.verifyCalls, 1);
    });

    test('hydrate does not trust a cache without a session token', () async {
      await build().verifyEmailCode('a@example.com', '123456');
      secure.values.clear();

      final AuthService fresh = build();
      await fresh.hydrate();

      expect(fresh.account.value, isNull);
    });

    test('signOut clears the token and the cached account', () async {
      final AuthService service = build();
      await service.verifyEmailCode('a@example.com', '123456');

      await service.signOut();

      expect(service.account.value, isNull);
      expect(secure.values, isEmpty);
      expect(await SignedInAccountStore().read(), isNull);
    });
  });

  group('Microsoft and Amazon (browser flow)', () {
    test('opens the provider URL, redeems the handoff with the PKCE verifier and signs in', () async {
      final AuthService service = build();
      webAuth.callbackToReturn = 'com.humpopgaming.foodmanager.auth://callback?handoff=h-1';

      final AuthResult result = await service.signInWithProvider(SignInProvider.microsoft);

      expect(result.ok, isTrue);
      expect(api.beginProvider, 'microsoft');
      expect(webAuth.openedUrl, api.providerUrl);
      expect(webAuth.openedScheme, 'com.humpopgaming.foodmanager.auth');
      expect(api.redeemedHandoff, 'h-1');
      expect(Pkce.fromVerifier(api.redeemedVerifier!).challenge, api.beginChallenge);
      expect(secure.values.values, contains('tok-1'));
      expect(service.account.value!.email, 'a@example.com');
    });

    test('the user closing the browser tab is a cancel: no error, no report, still signed out', () async {
      final AuthService service = build();
      webAuth.error = const WebAuthCancelledException();

      final AuthResult result = await service.signInWithProvider(SignInProvider.amazon);

      expect(result.failure, AuthFailure.cancelled);
      expect(reports, isEmpty);
      expect(service.account.value, isNull);
    });

    test('declining at the provider (error=cancelled) is also a cancel', () async {
      final AuthService service = build();
      webAuth.callbackToReturn = 'com.humpopgaming.foodmanager.auth://callback?error=cancelled';

      final AuthResult result = await service.signInWithProvider(SignInProvider.amazon);

      expect(result.failure, AuthFailure.cancelled);
      expect(api.redeemedHandoff, isNull);
    });

    test('a provider that is not set up says unavailable, before any browser opens', () async {
      final AuthService service = build();
      api.beginError = const AuthUnavailableException(error: 'provider_unavailable');

      final AuthResult result = await service.signInWithProvider(SignInProvider.amazon);

      expect(result.failure, AuthFailure.unavailable);
      expect(webAuth.opened, 0);
      expect(reports, isEmpty);
    });

    test('no connection is shown to the user but never reported, before any browser opens', () async {
      final AuthService service = build();
      api.beginError = const AuthOfflineException();

      final AuthResult result = await service.signInWithProvider(SignInProvider.microsoft);

      expect(result.failure, AuthFailure.offline);
      expect(webAuth.opened, 0);
      expect(reports, isEmpty);
    });

    test('losing the connection while redeeming is offline, not an error', () async {
      final AuthService service = build();
      webAuth.callbackToReturn = 'com.humpopgaming.foodmanager.auth://callback?handoff=h-1';
      api.redeemError = const AuthOfflineException();

      final AuthResult result = await service.signInWithProvider(SignInProvider.microsoft);

      expect(result.failure, AuthFailure.offline);
      expect(reports, isEmpty);
    });

    test('an unusable handoff fails without a report; a browser plugin crash is reported', () async {
      final AuthService service = build();
      webAuth.callbackToReturn = 'com.humpopgaming.foodmanager.auth://callback?handoff=h-1';
      api.redeemError = const AuthHandoffException();
      expect((await service.signInWithProvider(SignInProvider.microsoft)).failure, AuthFailure.failed);
      expect(reports, isEmpty);

      api.redeemError = null;
      webAuth.error = StateError('no browser');
      expect((await service.signInWithProvider(SignInProvider.microsoft)).failure, AuthFailure.failed);
      expect(reports, <String>['auth.web_flow:StateError']);
    });

    test('an unknown provider name is refused', () async {
      final AuthResult result = await build().signInWithProvider('facebook');

      expect(result.failure, AuthFailure.unavailable);
      expect(webAuth.opened, 0);
    });
  });

  group('Google (native)', () {
    test('exchanges the Google ID token for a session', () async {
      final AuthService service = build();

      final AuthResult result = await service.signInWithGoogle();

      expect(result.ok, isTrue);
      expect(api.googleIdToken, 'google-id-token');
      expect(secure.values.values, contains('tok-1'));
      expect(service.account.value!.email, 'a@example.com');
    });

    test('cancelling the Google account picker is a cancel', () async {
      final AuthService service = build();
      google.cancels = true;

      final AuthResult result = await service.signInWithGoogle();

      expect(result.failure, AuthFailure.cancelled);
      expect(api.googleCalls, 0);
      expect(reports, isEmpty);
    });

    test('offline after picking an account is offline, not an error', () async {
      final AuthService service = build();
      api.googleError = const AuthOfflineException();

      expect((await service.signInWithGoogle()).failure, AuthFailure.offline);
      expect(reports, isEmpty);
    });
  });

  test('a connection dropped mid-response is offline, not an error (#149)', () async {
    final AuthService service = build();
    api.verifyError = const HttpException('Connection closed while receiving data');

    final AuthResult result = await service.verifyEmailCode('a@example.com', '123456');

    expect(result.failure, AuthFailure.offline);
    expect(reports, isEmpty);
  });

  group('existing Google installs (no session token yet)', () {
    test('silently obtain a session when online', () async {
      google.account = const GoogleAccount(email: 'old@example.com', name: 'Old');
      final AuthService service = build();

      await service.restoreExistingGoogleSession();

      expect(api.googleCalls, 1);
      expect(secure.values.values, contains('tok-1'));
      expect(service.account.value, isNotNull);
    });

    test('stay as they were when offline: nothing thrown, nothing reported, retried later', () async {
      google.account = const GoogleAccount(email: 'old@example.com', name: 'Old');
      api.googleError = const AuthOfflineException();
      final AuthService service = build();

      await service.restoreExistingGoogleSession();

      expect(service.account.value, isNull);
      expect(secure.values, isEmpty);
      expect(reports, isEmpty);

      api.googleError = null;
      await service.restoreExistingGoogleSession();
      expect(api.googleCalls, 2);
      expect(service.account.value, isNotNull);
    });

    test('do nothing when a session token already exists, or Google is not signed in', () async {
      google.account = const GoogleAccount(email: 'old@example.com', name: 'Old');
      secure.values['alexa_session_token'] = 'existing';
      await build().restoreExistingGoogleSession();
      expect(api.googleCalls, 0);

      secure.values.clear();
      google.account = null;
      await build().restoreExistingGoogleSession();
      expect(api.googleCalls, 0);
    });

    test('a server refusal is reported once with an auth.* area', () async {
      google.account = const GoogleAccount(email: 'old@example.com', name: 'Old');
      api.googleError = const AuthApiException(statusCode: 500);
      final AuthService service = build();

      await service.restoreExistingGoogleSession();

      expect(reports, <String>['auth.google_session:AuthApiException']);
    });
  });

  group('linked sign-in methods', () {
    const SignInMethodInfo emailA = SignInMethodInfo(id: 'm1', provider: 'email', email: 'a@example.com');
    const SignInMethodInfo emailB = SignInMethodInfo(id: 'm2', provider: 'email', email: 'b@example.com');

    Future<AuthService> signedIn() async {
      final AuthService service = build();
      await service.verifyEmailCode('a@example.com', '123456');
      return service;
    }

    test('refreshMethods publishes the server list and caches it', () async {
      final AuthService service = await signedIn();
      api.serverMethods = <SignInMethodInfo>[emailA, emailB];

      final AuthResult result = await service.refreshMethods();

      expect(result.ok, isTrue);
      expect(service.account.value!.methods.map((SignInMethodInfo m) => m.id), <String>['m1', 'm2']);
      expect((await SignedInAccountStore().read())!.methods, hasLength(2));
    });

    test('refreshMethods offline keeps the cached list and reports offline without an error report', () async {
      final AuthService service = await signedIn();
      api.methodsError = const AuthOfflineException();

      final AuthResult result = await service.refreshMethods();

      expect(result.failure, AuthFailure.offline);
      expect(service.account.value!.methods, hasLength(1));
      expect(reports, isEmpty);
    });

    test('a revoked session (401) signs the app out locally', () async {
      final AuthService service = await signedIn();
      api.methodsError = const AuthUnauthorizedException();

      final AuthResult result = await service.refreshMethods();

      expect(result.failure, AuthFailure.signedOut);
      expect(service.account.value, isNull);
      expect(secure.values, isEmpty);
    });

    test('removeMethod deletes on the server and updates the list', () async {
      final AuthService service = await signedIn();
      api.serverMethods = <SignInMethodInfo>[emailA, emailB];
      await service.refreshMethods();

      final AuthResult result = await service.removeMethod(emailB);

      expect(result.ok, isTrue);
      expect(api.removedProvider, 'email');
      expect(api.removedId, 'm2');
      expect(service.account.value!.methods.map((SignInMethodInfo m) => m.id), <String>['m1']);
    });

    test('removing the only method is refused by the server (last_method) and nothing changes', () async {
      final AuthService service = await signedIn();
      api.removeError = const AuthLastMethodException();

      final AuthResult result = await service.removeMethod(emailA);

      expect(result.failure, AuthFailure.lastMethod);
      expect(service.account.value!.methods, hasLength(1));
      expect(reports, isEmpty);
    });

    test('removeMethod offline says so and changes nothing', () async {
      final AuthService service = await signedIn();
      api.removeError = const AuthOfflineException();

      expect((await service.removeMethod(emailA)).failure, AuthFailure.offline);
      expect(service.account.value!.methods, hasLength(1));
    });

    test('adding an email method sends the address and code and publishes the new list', () async {
      final AuthService service = await signedIn();
      api.serverMethods = <SignInMethodInfo>[emailA, emailB];

      final AuthResult result = await service.verifyEmailCode('b@example.com', '654321', addToAccount: true);

      expect(result.ok, isTrue);
      expect(api.addedVia, 'email');
      expect(api.addedEmail, 'b@example.com');
      expect(api.addedCode, '654321');
      expect(api.verifyCalls, 1, reason: 'the add path does not sign in again');
      expect(service.account.value!.methods, hasLength(2));
    });

    test('adding a method that belongs to another account yields a merge offer and changes nothing', () async {
      final AuthService service = await signedIn();
      const MergeOffer offer = MergeOffer(ticket: 't-1', otherEmail: 'y@example.com', otherProviders: <String>['amazon']);
      api.addResult = const AddMethodResult.merge(offer);

      final AuthResult result = await service.verifyEmailCode('y@example.com', '123456', addToAccount: true);

      expect(result.ok, isFalse);
      expect(result.failure, AuthFailure.mergeRequired);
      expect(result.mergeOffer!.ticket, 't-1');
      expect(service.account.value!.methods, hasLength(1));
    });

    test('adding with a wrong or expired code reports it like sign-in does', () async {
      final AuthService service = await signedIn();
      api.addError = const AuthCodeException(expired: false, attemptsLeft: 2);
      final AuthResult wrong = await service.verifyEmailCode('b@example.com', '000000', addToAccount: true);
      api.addError = const AuthCodeException(expired: true);
      final AuthResult expired = await service.verifyEmailCode('b@example.com', '000000', addToAccount: true);

      expect(wrong.failure, AuthFailure.codeMismatch);
      expect(wrong.attemptsLeft, 2);
      expect(expired.failure, AuthFailure.codeExpired);
      expect(reports, isEmpty);
    });

    test('adding Google and a browser provider go through the add endpoints, not sign-in', () async {
      final AuthService service = await signedIn();
      api.serverMethods = <SignInMethodInfo>[emailA, emailB];

      expect((await service.signInWithGoogle(addToAccount: true)).ok, isTrue);
      expect(api.addedVia, 'google');
      expect(api.googleCalls, 0);

      webAuth.callbackToReturn = 'com.humpopgaming.foodmanager.auth://callback?handoff=h-add';
      expect((await service.signInWithProvider(SignInProvider.amazon, addToAccount: true)).ok, isTrue);
      expect(api.addedVia, 'web');
      expect(api.redeemedHandoff, isNull);
    });

    test('merge confirms the ticket and publishes the merged list', () async {
      final AuthService service = await signedIn();
      api.serverMethods = <SignInMethodInfo>[emailA, emailB];

      final AuthResult result = await service.merge(const MergeOffer(ticket: 't-1'));

      expect(result.ok, isTrue);
      expect(api.mergedTicket, 't-1');
      expect(service.account.value!.methods, hasLength(2));
    });

    test('merge with an expired ticket or no connection fails cleanly', () async {
      final AuthService service = await signedIn();
      api.mergeError = const AuthTicketException();
      expect((await service.merge(const MergeOffer(ticket: 't'))).failure, AuthFailure.ticketInvalid);
      api.mergeError = const AuthOfflineException();
      expect((await service.merge(const MergeOffer(ticket: 't'))).failure, AuthFailure.offline);
      expect(reports, isEmpty);
    });

    test('every method action needs a session: signed out is reported, nothing is sent', () async {
      final AuthService service = build();

      expect((await service.refreshMethods()).failure, AuthFailure.signedOut);
      expect((await service.removeMethod(emailA)).failure, AuthFailure.signedOut);
      expect((await service.verifyEmailCode('b@example.com', '123456', addToAccount: true)).failure, AuthFailure.signedOut);
      expect(api.listCalls, 0);
      expect(api.removedId, isNull);
      expect(api.addedVia, isNull);
    });
  });
}
