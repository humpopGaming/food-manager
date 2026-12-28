import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/main.dart' show FoodManagerApp;
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Spec 030 (multi-provider sign-in and identity) device suite, one `testWidgets` per
/// `specs/030-multi-provider-sign-in-and-identity/quickstart.md` scenario 1-5.
///
/// Runs against the branch API started locally with `ASPNETCORE_ENVIRONMENT=Development`
/// (email sender = dev code sink), never the dev or prod AWS API:
///
/// ```powershell
/// flutter test --flavor dev integration_test/multi_provider_sign_in_and_identity_test.dart `
///   --dart-define=API_BASE_URL=https://10.0.2.2:5001
/// ```
///
/// Real Google/Microsoft/Amazon logins and the real Alexa app cannot be driven here; see
/// `specs/030-multi-provider-sign-in-and-identity/agent-checks.md`.

const String _apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'https://10.0.2.2:5001');

/// The local API's Alexa OAuth client (appsettings.json defaults), used to play Amazon's part in
/// scenario 5.
const String _alexaClientId = String.fromEnvironment('ALEXA_CLIENT_ID', defaultValue: 'change-me-in-production');
const String _alexaClientSecret =
    String.fromEnvironment('ALEXA_CLIENT_SECRET', defaultValue: 'change-me-in-production');

int _emailCounter = 0;

/// A unique address per call so tests never depend on each other or on earlier runs.
String _uniqueEmail() => 't${DateTime.now().millisecondsSinceEpoch}-${_emailCounter++}@example.test';

class _Response {
  _Response(this.status, this.text, this.headers);
  final int status;
  final String text;
  final HttpHeaders headers;

  Map<String, dynamic> get json => (jsonDecode(text) as Map<dynamic, dynamic>).cast<String, dynamic>();
}

/// Minimal HTTP helper for the parts of each scenario a person (or Amazon) would do outside the
/// app: the dev code sink, email start/verify, and the OAuth calls.
class _Http {
  final HttpClient _client = HttpClient()..badCertificateCallback = (_, __, ___) => true;

  /// The cookies the server set, sent back like a browser would: the Alexa linking session is
  /// bound to the browser that opened `/oauth/authorize`.
  final Map<String, String> _cookies = <String, String>{};

  Future<_Response> send(
    String method,
    String path, {
    Object? jsonBody,
    String? formBody,
    Map<String, String> headers = const <String, String>{},
  }) async {
    final HttpClientRequest request = await _client.openUrl(method, Uri.parse('$_apiBaseUrl$path'));
    request.followRedirects = false;
    headers.forEach(request.headers.set);
    if (_cookies.isNotEmpty) {
      request.headers.set(HttpHeaders.cookieHeader, _cookies.entries.map((MapEntry<String, String> e) => '${e.key}=${e.value}').join('; '));
    }
    if (jsonBody != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(jsonBody));
    } else if (formBody != null) {
      request.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      request.write(formBody);
    }
    final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 20));
    final String text = await utf8.decodeStream(response);
    for (final Cookie cookie in response.cookies) {
      _cookies[cookie.name] = cookie.value;
    }
    return _Response(response.statusCode, text, response.headers);
  }

  Future<String> latestCode(String email) async {
    final _Response r = await send('GET', '/dev/email-codes/latest?email=${Uri.encodeQueryComponent(email)}');
    expect(r.status, 200, reason: 'dev code sink should hold a code for $email');
    return r.json['code'] as String;
  }

  /// Development-only: forgets every pending code, resend cooldown and rate counter on the local
  /// API, so a run starts clean however many times the suite ran in the last hour (the emulator
  /// is one shared IP) and never has to wait out the 60 second resend cooldown.
  Future<void> resetEmailCodes() async {
    final _Response r = await send('POST', '/dev/email-codes/reset');
    expect(r.status, 204, reason: 'the dev API should clear its email-code state');
  }

  /// Email start + verify over HTTP; returns the `SignInResponse`.
  Future<Map<String, dynamic>> signInByEmail(String email) async {
    final _Response start = await send('POST', '/auth/email/start',
        jsonBody: <String, Object>{'email': email, 'requestId': 'req-${DateTime.now().microsecondsSinceEpoch}'});
    expect(start.status, 202);
    final String code = await latestCode(email);
    final _Response verify =
        await send('POST', '/auth/email/verify', jsonBody: <String, Object>{'email': email, 'code': code, 'deviceId': 'test-http'});
    expect(verify.status, 200);
    return verify.json;
  }
}

/// An auth base URL nothing listens on: connecting is refused straight away, which the app sees
/// as a `SocketException`, exactly like a phone with no signal. (The app uses `dart:io`'s
/// `HttpClient` throughout, so the seam is the base URL rather than an injected client.)
const String _offlineAuthBaseUrl = 'http://127.0.0.1:1';

Future<void> _waitFor(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 20)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) throw TestFailure('Timed out waiting for $finder');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _waitForGone(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 20)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isNotEmpty) {
    if (DateTime.now().isAfter(deadline)) throw TestFailure('Timed out waiting for $finder to disappear');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A disabled button swallows a tap silently (for example while a page is still refreshing or a
/// request is in flight), which looks like "the next widget never appeared". Wait for it to enable.
Future<void> _waitUntilEnabled(WidgetTester tester, Finder finder,
    {Duration timeout = const Duration(seconds: 20)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  bool disabled() {
    final Widget w = tester.widget(finder.first);
    return w is ButtonStyleButton && w.onPressed == null;
  }

  while (disabled()) {
    if (DateTime.now().isAfter(deadline)) throw TestFailure('Timed out waiting for $finder to be enabled');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  // Settings is a lazily built list: an entry below (or, after the list shrinks, above) the fold
  // does not exist until it is scrolled to.
  final DateTime until = DateTime.now().add(const Duration(seconds: 3));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(until)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (finder.evaluate().isEmpty && find.byType(Scrollable).evaluate().isNotEmpty) {
    for (final double delta in <double>[300, -300]) {
      try {
        await tester.scrollUntilVisible(finder, delta, scrollable: find.byType(Scrollable).first, maxScrolls: 40);
        break;
      } catch (_) {
        /* not in this direction */
      }
    }
  }
  await _waitFor(tester, finder);
  await _waitUntilEnabled(tester, finder);
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 300));
}

/// [wholeApp] mounts `FoodManagerApp` itself, so app-level wiring (such as the voice-list dialog) runs.
Future<AppServices> _boot(WidgetTester tester, {AppServices? services, bool wholeApp = false}) async {
  final AppServices s = services ?? AppServices();
  // Real Keystore-backed storage persists across tests: start each one signed out.
  await s.sessionTokenStore.clearSessionToken();
  await tester.pumpWidget(wholeApp ? FoodManagerApp(services: s) : MaterialApp(home: RootShellPage(services: s)));
  await tester.pump(const Duration(seconds: 1));
  return s;
}

Future<void> _openSettings(WidgetTester tester) async {
  await _tap(tester, find.text('Settings').last);
}

/// Settings -> Sign in -> Continue with email -> address -> Send code -> code from the dev sink -> Verify.
Future<void> _signInByEmailUi(WidgetTester tester, _Http http, String email) async {
  await _tap(tester, find.byKey(const Key('settings-sign-in')));
  await _enterEmailAndCode(tester, http, email);
  await _waitFor(tester, find.text('Signed in as'));
}

Future<void> _enterEmailAndCode(WidgetTester tester, _Http http, String email) async {
  await _tap(tester, find.byKey(const Key('sign-in-email')));
  await _waitFor(tester, find.byKey(const Key('email-address-field')));
  await tester.enterText(find.byKey(const Key('email-address-field')), email);
  await tester.pump();
  await _tap(tester, find.byKey(const Key('email-send-code')));
  await _waitFor(tester, find.byKey(const Key('email-code-field')));
  final String code = await http.latestCode(email);
  await tester.enterText(find.byKey(const Key('email-code-field')), code);
  await tester.pump();
  await _tap(tester, find.byKey(const Key('email-verify')));
}

void main() {
  final IntegrationTestWidgetsFlutterBinding binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final Directory root = await getTemporaryDirectory();
    final Directory fresh = await root.createTemp('fm_signin_');
    PathProviderPlatform.instance = _FreshDirPathProvider(fresh);
  });

  testWidgets('1. email-code sign-in end to end', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final _Http http = _Http();
    await http.resetEmailCodes();
    final String email = _uniqueEmail();
    await _boot(tester);
    await _openSettings(tester);
    await binding.takeScreenshot('s1-settings-signed-out');

    await _tap(tester, find.byKey(const Key('settings-sign-in')));
    await _waitFor(tester, find.byKey(const Key('sign-in-email')));
    await binding.takeScreenshot('s1-chooser');

    await _tap(tester, find.byKey(const Key('sign-in-email')));
    await _waitFor(tester, find.byKey(const Key('email-address-field')));
    await tester.enterText(find.byKey(const Key('email-address-field')), email);
    await tester.pump();
    await _tap(tester, find.byKey(const Key('email-send-code')));
    await _waitFor(tester, find.byKey(const Key('email-code-field')));
    // The code step says "We sent a 6-digit code to <address>." in one Text, so match by substring.
    expect(find.textContaining(email), findsWidgets);
    expect(find.textContaining('Resend code'), findsOneWidget);
    await binding.takeScreenshot('s1-code-screen');

    final String code = await http.latestCode(email);
    await tester.enterText(find.byKey(const Key('email-code-field')), code);
    await tester.pump();
    await _tap(tester, find.byKey(const Key('email-verify')));
    await _waitFor(tester, find.text('Signed in as'));
    expect(find.textContaining(email), findsWidgets);
    await binding.takeScreenshot('s1-signed-in');

    // Single use: the same code again is refused.
    final _Response again = await http.send('POST', '/auth/email/verify',
        jsonBody: <String, Object>{'email': email, 'code': code, 'deviceId': 'test-http'});
    expect(again.status, 400);
    expect(again.json['error'], 'code_expired');
  });

  testWidgets('2. linked sign-in methods: list, add, remove, refuse last', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final _Http http = _Http();
    await http.resetEmailCodes();
    final String a = _uniqueEmail();
    final String b = _uniqueEmail();
    await _boot(tester);
    await _openSettings(tester);
    await _signInByEmailUi(tester, http, a);

    await _tap(tester, find.byKey(const Key('settings-linked-methods')));
    await _waitFor(tester, find.text('Email · $a'));
    expect(find.text('Your only sign-in method. Delete your account to remove it.'), findsOneWidget);
    await binding.takeScreenshot('s2-one-method');

    await _tap(tester, find.byKey(const Key('linked-methods-add')));
    await _enterEmailAndCode(tester, http, b);
    await _waitFor(tester, find.text('Email · $b'));
    expect(find.text('Email · $a'), findsOneWidget);
    await binding.takeScreenshot('s2-two-methods');

    await _tap(tester, find.byKey(const Key('linked-method-remove-1')));
    await _tap(tester, find.byKey(const Key('linked-method-remove-confirm')));
    await _waitForGone(tester, find.text('Email · $b'));
    expect(find.text('Email · $a'), findsOneWidget);
    await binding.takeScreenshot('s2-after-remove');
  });

  testWidgets('3. merge after proof of both', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final _Http http = _Http();
    await http.resetEmailCodes();
    final String x = _uniqueEmail();
    final String y = _uniqueEmail();
    await http.signInByEmail(y); // account Y exists before the UI part
    await http.resetEmailCodes(); // Y's code was just used; clear its resend cooldown for the in-app step
    await _boot(tester);
    await _openSettings(tester);
    await _signInByEmailUi(tester, http, x);

    await _tap(tester, find.byKey(const Key('settings-linked-methods')));
    await _waitFor(tester, find.byKey(const Key('linked-methods-add')));
    await _tap(tester, find.byKey(const Key('linked-methods-add')));
    await _enterEmailAndCode(tester, http, y);
    await _waitFor(tester, find.text('This sign-in belongs to another Food Manager account'));
    await binding.takeScreenshot('s3-merge-dialog');

    await _tap(tester, find.byKey(const Key('merge-confirm')));
    await _waitFor(tester, find.text('Email · $y'));
    expect(find.text('Email · $x'), findsOneWidget);
    await binding.takeScreenshot('s3-merged');

    // Signing in with Y now reaches the same account as X. Y's code was requested through the UI a
    // moment ago, so clear the resend cooldown first or the server rightly answers 429.
    await http.resetEmailCodes();
    final Map<String, dynamic> viaY = await http.signInByEmail(y);
    final List<dynamic> methods = (viaY['account'] as Map<String, dynamic>)['methods'] as List<dynamic>;
    final Set<String?> addresses = methods.map((dynamic m) => (m as Map<String, dynamic>)['email'] as String?).toSet();
    expect(addresses, <String?>{x, y});
  });

  testWidgets('4. offline sign-in shows a message and Retry; the list stays usable', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final String email = _uniqueEmail();
    await _boot(tester, services: AppServices(authBaseUrl: _offlineAuthBaseUrl));
    await _openSettings(tester);

    await _tap(tester, find.byKey(const Key('settings-sign-in')));
    await _tap(tester, find.byKey(const Key('sign-in-email')));
    await _waitFor(tester, find.byKey(const Key('email-address-field')));
    await tester.enterText(find.byKey(const Key('email-address-field')), email);
    await tester.pump();
    await _tap(tester, find.byKey(const Key('email-send-code')));
    await _waitFor(tester, find.text('No connection. Sign-in needs the internet.'), timeout: const Duration(seconds: 15));
    expect(find.byKey(const Key('sign-in-offline-retry')), findsOneWidget);
    await binding.takeScreenshot('s4-offline-message');

    await _tap(tester, find.byKey(const Key('sign-in-offline-retry')));
    await _waitFor(tester, find.text('No connection. Sign-in needs the internet.'));
    await binding.takeScreenshot('s4-offline-after-retry');

    // Back to the app: the list and on-device Categorisation are unaffected.
    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 500));
    await _tap(tester, find.text('My Lists'));
    await _waitFor(tester, find.text('My List'));
    await _tap(tester, find.text('My List'));
    await _waitFor(tester, find.byKey(const Key('fm-add-item-bar-name')));
    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'milk');
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
    await _waitFor(tester, find.text('Milk', findRichText: true));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.byWidgetPredicate((Widget w) => w is Text && (w.data ?? '').toLowerCase().contains('uncategori')),
      findsNothing,
    );
    await binding.takeScreenshot('s4-milk-categorised');
  });

  testWidgets('5. Alexa connect with a non-Google sign-in, by account', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final _Http http = _Http();
    await http.resetEmailCodes();
    final String z = _uniqueEmail();
    await _boot(tester);
    await _openSettings(tester);
    await _signInByEmailUi(tester, http, z);
    // The linking page asks for another code for the same address: clear the 60 second resend cooldown.
    await http.resetEmailCodes();

    await _linkAlexaOverHttp(http, z);

    // In the app: Connect to Alexa -> instructions -> Check connection -> Connected.
    await _tap(tester, find.text('Connect to Alexa'));
    await _waitFor(tester, find.textContaining('with the same method you use in Food Manager'));
    expect(find.textContaining('same Google account'), findsNothing);
    await binding.takeScreenshot('s5-instructions');
    await _tap(tester, find.byKey(const Key('connect-flow-confirm')));
    await _waitFor(tester, find.byKey(const Key('connect-flow-done')));
    expect(find.text('Connected'), findsWidgets);
    await binding.takeScreenshot('s5-connected');
  });

  testWidgets('6. the help page names the problem, then notices the relink by itself', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final _Http http = _Http();
    await http.resetEmailCodes();
    final String z = _uniqueEmail();
    await _boot(tester);
    await _openSettings(tester);
    await _signInByEmailUi(tester, http, z);
    await http.resetEmailCodes();

    // Alexa is not linked yet: Check connection fails and the help page shows one matching card.
    await _tap(tester, find.text('Connect to Alexa'));
    await _tap(tester, find.byKey(const Key('connect-flow-confirm')));
    await _waitFor(tester, find.byKey(const Key('diagnosis-card-notLinked')));
    expect(find.text("Alexa isn't linked yet"), findsOneWidget);
    expect(find.byKey(const Key('troubleshooting-try-again')), findsOneWidget);
    await binding.takeScreenshot('s6-not-linked-card');

    // The user finishes in the Alexa app (played here over HTTP) and does not touch Food Manager:
    // the open help page notices within a few checks, announces it and closes onto Connected.
    await _linkAlexaOverHttp(http, z);
    await _waitFor(tester, find.byKey(const Key('connect-flow-done')), timeout: const Duration(seconds: 30));
    // The Connected screen is built underneath as the help page animates closed.
    await _waitForGone(tester, find.byKey(const Key('diagnosis-card-notLinked')));
    expect(find.text('Connected'), findsWidgets);
    await binding.takeScreenshot('s6-detected');
  });

  testWidgets("7. Alexa's voice list is on another phone: a blocking dialog on any page (issue #93)",
      (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final _Http http = _Http();
    await http.resetEmailCodes();
    final String z = _uniqueEmail();

    // An earlier install (device 'other-phone') made a list the account's voice list; Alexa is linked.
    final Map<String, dynamic> earlier = await http.signInByEmail(z);
    // A device id unique to this run, with its secret: the API registers the first secret it
    // sees for a device id, so a fixed id would be refused on the next run.
    final _Response designate = await http.send('POST', '/users/me/voice-list',
        jsonBody: <String, Object>{
          'deviceId': 'other-phone-${DateTime.now().microsecondsSinceEpoch}',
          'listName': 'Weekly shop',
        },
        headers: <String, String>{
          'Authorization': 'Bearer ${earlier['sessionToken']}',
          'X-Device-Secret': 'integration-test-other-phone-secret-0123456',
        });
    expect(designate.status, 200);
    await http.resetEmailCodes();
    await _linkAlexaOverHttp(http, z);
    await http.resetEmailCodes();

    // This fresh install signs in to the same account: the dialog appears over Settings and
    // cannot be dismissed.
    await _boot(tester, wholeApp: true);
    // The whole app offers its guided tour (decline it), then shows its analytics notice; get past both
    // like a user would.
    await _waitFor(tester, find.byKey(const Key('first-launch-not-now')));
    await _tap(tester, find.byKey(const Key('first-launch-not-now')));
    await _waitFor(tester, find.byKey(const Key('analytics-disclosure-got-it')));
    await _tap(tester, find.byKey(const Key('analytics-disclosure-got-it')));
    await _openSettings(tester);
    await _signInByEmailUi(tester, http, z);
    await _waitFor(tester, find.byKey(const Key('voice-list-gap-choose')), timeout: const Duration(seconds: 30));
    expect(find.textContaining('Weekly shop'), findsWidgets);
    await binding.takeScreenshot('s7-dialog');
    await tester.tapAt(const Offset(4, 4));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('voice-list-gap-choose')), findsOneWidget);

    // Choosing a list on this phone points Alexa at it and the dialog goes.
    await _tap(tester, find.byKey(const Key('voice-list-gap-choose')));
    await _waitFor(tester, find.text('Choose a list for Alexa'));
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester, find.text('My List').last);
    await _waitForGone(tester, find.byKey(const Key('voice-list-gap-choose')), timeout: const Duration(seconds: 30));
    await binding.takeScreenshot('s7-resolved');
  });
}

/// Plays the Alexa app's and Amazon's part over HTTP for [email]: opens the linking page, signs in
/// there by email code, and exchanges the authorization code for tokens. Afterwards the server
/// holds an Alexa link for that account, exactly as after a real "Enable to Use".
Future<void> _linkAlexaOverHttp(_Http http, String email) async {
  const String redirect = 'https://pitangui.amazon.com/api/skill/link/TEST';
  final _Response page = await http.send('GET',
      '/oauth/authorize?client_id=${Uri.encodeQueryComponent(_alexaClientId)}&redirect_uri=${Uri.encodeQueryComponent(redirect)}&state=s&response_type=code');
  expect(page.status, 200);
  expect(page.headers.contentType?.mimeType, 'text/html');
  // A method that is not configured on the local API is hidden, so Amazon (which needs a Login
  // with Amazon security profile) is only present on a server that has one; when present it is first.
  final int amazonAt = page.text.indexOf('data-option="amazon"');
  final int googleAt = page.text.indexOf('data-option="google"');
  final int emailAt = page.text.indexOf('data-option="email"');
  expect(emailAt, greaterThanOrEqualTo(0), reason: 'the email option is offered');
  if (amazonAt >= 0) expect(amazonAt, lessThan(googleAt), reason: 'Amazon is listed first');

  final RegExp pendingRe = RegExp(r'/oauth/email\?pending=([A-Za-z0-9]+)');
  final String pending = pendingRe.firstMatch(page.text)!.group(1)!;
  final _Response form = await http.send('GET', '/oauth/email?pending=$pending');
  expect(form.status, 200);
  final String csrf = RegExp(r'name="csrf" value="([^"]+)"').firstMatch(form.text)!.group(1)!;
  final _Response sent = await http.send('POST', '/oauth/email/send',
      formBody: 'pending=$pending&csrf=${Uri.encodeQueryComponent(csrf)}&email=${Uri.encodeQueryComponent(email)}');
  expect(sent.status, 200);
  final String code = await http.latestCode(email);
  final _Response done = await http.send('POST', '/oauth/email/verify',
      formBody: 'pending=$pending&csrf=${Uri.encodeQueryComponent(csrf)}&email=${Uri.encodeQueryComponent(email)}&code=$code');
  expect(done.status, 302);
  final Uri location = Uri.parse(done.headers.value('location')!);
  expect(location.host, 'pitangui.amazon.com');
  final String authCode = location.queryParameters['code']!;

  final String basic = base64Encode(utf8.encode('$_alexaClientId:$_alexaClientSecret'));
  final _Response token = await http.send('POST', '/oauth/token',
      formBody: 'grant_type=authorization_code&code=${Uri.encodeQueryComponent(authCode)}&redirect_uri=${Uri.encodeQueryComponent(redirect)}',
      headers: <String, String>{'Authorization': 'Basic $basic'});
  expect(token.status, 200);
}

class _FreshDirPathProvider extends PathProviderPlatform {
  _FreshDirPathProvider(this._dir);
  final Directory _dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => _dir.path;

  @override
  Future<String?> getTemporaryPath() async => _dir.path;
}
