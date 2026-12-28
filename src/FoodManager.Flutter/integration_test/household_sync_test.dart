import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Household (shared list) sync device suite: a list shared from "another phone" stays in step with
/// this app, in both directions, over the real API round trip.
///
/// "The other phone" is played over HTTP by this test (the household endpoints identify a device by
/// its `deviceId`, with no sign-in), and this app is the real app on the emulator. Run against the
/// branch API started locally in Development, never the dev or prod AWS API:
///
/// ```powershell
/// $env:ASPNETCORE_ENVIRONMENT = 'Development'
/// dotnet run --project src/FoodManager.Api --urls https://0.0.0.0:5001   # in another terminal
/// cd src/FoodManager.Flutter
/// flutter test --flavor dev integration_test/household_sync_test.dart --dart-define=API_BASE_URL=https://10.0.2.2:5001
/// ```
///
/// Covers: joining with an invite code; another phone's item appearing after a refresh; a voice item
/// (stored Uncategorised, as the Alexa path leaves it) being categorised here and sent back (#123); and
/// an item added here reaching the server; a note and Strike-through surviving a sync; the sharer's
/// badge colour arriving on join; and leaving.
const String _apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'https://10.0.2.2:5001');
// Unique per run: the API registers the first secret it sees for a device id, so a fixed id
// would be refused on the next run against the same local database.
final String _otherDevice = 'integration-test-other-phone-${DateTime.now().microsecondsSinceEpoch}';
const String _otherDeviceSecret = 'integration-test-other-phone-secret-0123456';

class _Api {
  final HttpClient _client = HttpClient()..badCertificateCallback = (_, __, ___) => true;

  /// Decoded JSON (or null for an empty body) and the status.
  Future<(int, Object?)> send(String method, String path, {Object? body}) async {
    final HttpClientRequest request = await _client.openUrl(method, Uri.parse('$_apiBaseUrl$path'));
    request.headers.set('X-Device-Secret', _otherDeviceSecret);
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 20));
    final String text = await utf8.decodeStream(response);
    return (response.statusCode, text.isEmpty ? null : jsonDecode(text));
  }

  /// The other phone starts a shared list with one item and invites "this phone".
  Future<({String householdId, String code, String categoryId})> startSharedList(String name, String firstItem) async {
    // The built-in categories have the same ids on every install; a custom category would not.
    const String categoryId = '00000000-0002-0002-0002-000000000000'; // Bakery
    final DateTime now = DateTime.now().toUtc();
    final (int status, Object? json) = await send('POST', '/households/invites', body: <String, Object?>{
      'deviceId': _otherDevice,
      'name': name,
      'inviteeLabel': 'This phone',
      'badgeColor': 'plum',
      'categories': <Object>[
        <String, Object?>{'id': categoryId, 'name': 'Bakery', 'displayOrder': 2, 'isSystemDefault': true},
      ],
      'items': <Object>[
        <String, Object?>{
          'id': const Uuid().v4(),
          'name': firstItem,
          'quantity': null,
          'unit': null,
          'categoryId': categoryId,
          'categoryName': 'Bakery',
          'source': 'Manual',
          'isPurchased': false,
          'createdAt': now.toIso8601String(),
          'updatedAt': now.toIso8601String(),
        },
      ],
    });
    expect(status, 201, reason: 'the local API should create the shared list: $json');
    final Map<String, Object?> map = (json as Map<Object?, Object?>).cast<String, Object?>();
    return (
      householdId: map['householdId']! as String,
      code: map['inviteCode']! as String,
      categoryId: categoryId,
    );
  }

  Future<void> otherPhoneAdds(String householdId, String categoryId, String name) async {
    final (int status, Object? json) = await send('POST', '/households/$householdId/items', body: <String, Object?>{
      'deviceId': _otherDevice,
      'id': const Uuid().v4(),
      'name': name,
      'categoryId': categoryId,
      'source': 'Manual',
    });
    expect(status, 201, reason: 'the other phone should be able to add an item: $json');
  }

  /// Stores an item the way the Alexa path does: Uncategorised, `Source = Voice`.
  Future<void> voiceAdds(String householdId, String name) async {
    final (int status, Object? json) = await send('POST', '/households/$householdId/items', body: <String, Object?>{
      'deviceId': _otherDevice,
      'id': const Uuid().v4(),
      'name': name,
      'categoryId': '00000000-0009-0009-0009-000000000000', // Uncategorized
      'source': 'Voice',
    });
    expect(status, 201, reason: 'the voice item should be stored: $json');
  }

  Future<String?> categoryOf(String householdId, String name) async {
    final (int status, Object? json) = await send('GET', '/households/$householdId/items?deviceId=$_otherDevice');
    expect(status, 200);
    for (final Object? i in json! as List<Object?>) {
      final Map<Object?, Object?> item = i! as Map<Object?, Object?>;
      if ((item['name']! as String).toLowerCase() == name.toLowerCase()) return item['categoryId'] as String;
    }
    return null;
  }

  /// The other phone adds a note to an item and Strikes it through.
  Future<void> otherPhoneAnnotates(String householdId, String name, {required String note}) async {
    final (int _, Object? json) = await send('GET', '/households/$householdId/items?deviceId=$_otherDevice');
    final Map<Object?, Object?> item = (json! as List<Object?>)
        .cast<Map<Object?, Object?>>()
        .firstWhere((Map<Object?, Object?> i) => (i['name']! as String).toLowerCase() == name.toLowerCase());
    final (int status, Object? updated) =
        await send('PUT', '/households/$householdId/items/${item['id']}', body: <String, Object?>{
      'deviceId': _otherDevice,
      'name': item['name'],
      'categoryId': item['categoryId'],
      'note': note,
      'isStruck': true,
      'isPurchased': false,
    });
    expect(status, 200, reason: 'the other phone should be able to edit an item: $updated');
  }

  Future<List<String>> itemNames(String householdId) async {
    final (int status, Object? json) = await send('GET', '/households/$householdId/items?deviceId=$_otherDevice');
    expect(status, 200);
    return <String>[for (final Object? i in json! as List<Object?>) (i! as Map<Object?, Object?>)['name']! as String];
  }
}

class _FreshDirPathProvider extends PathProviderPlatform {
  _FreshDirPathProvider(this.dir);
  final Directory dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => dir.path;

  @override
  Future<String?> getTemporaryPath() async => dir.path;

  @override
  Future<String?> getApplicationSupportPath() async => dir.path;
}

Future<void> _waitFor(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 30)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      final String onScreen = find
          .byType(RichText)
          .evaluate()
          .map((Element e) => (e.widget as RichText).text.toPlainText())
          .where((String t) => t.isNotEmpty)
          .join(' | ');
      throw TestFailure('Timed out waiting for $finder. On screen: $onScreen');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _waitUntil(WidgetTester tester, Future<bool> Function() condition, String what,
    {Duration timeout = const Duration(seconds: 30)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) throw TestFailure('Timed out waiting for $what');
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// An item or list name, ignoring capitalisation (the app capitalises names typed here, while items
/// that arrive from another phone are shown as that phone sent them).
Finder _text(String s) =>
    find.byWidgetPredicate((Widget w) => w is RichText && w.text.toPlainText().toLowerCase() == s.toLowerCase());

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final Directory root = await getTemporaryDirectory();
    PathProviderPlatform.instance = _FreshDirPathProvider(await root.createTemp('fm_sync_'));
  });

  testWidgets('a shared list stays in step with another phone, in both directions', (WidgetTester tester) async {
    final _Api api = _Api();
    final String listName = 'Sync ${DateTime.now().millisecondsSinceEpoch % 100000}';
    final ({String householdId, String code, String categoryId}) shared = await api.startSharedList(listName, 'bread');

    final AppServices services = AppServices();
    await tester.pumpWidget(MaterialApp(home: RootShellPage(services: services)));
    await tester.pump(const Duration(seconds: 1));

    // Join with the invite code (Settings -> Shared Lists -> Redeem invite code).
    await tester.tap(find.text('Settings').last);
    await tester.pump(const Duration(milliseconds: 500));
    final Finder codeField =
        find.byWidgetPredicate((Widget w) => w is TextField && w.decoration?.hintText == 'Enter 5-digit code');
    await tester.scrollUntilVisible(codeField, 300, scrollable: find.byType(Scrollable).first, maxScrolls: 40);
    await tester.enterText(codeField, shared.code);
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Join'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Join'));
    await tester.pump(const Duration(seconds: 3)); // the redeem round trip; the list itself is the proof

    // The shared list is on My Lists with the other phone's first item.
    await tester.tap(find.text('My Lists').last);
    await _waitFor(tester, _text(listName));
    // It starts with the badge colour the other phone had when it shared.
    expect((await services.listRepository.getAllOrdered()).firstWhere((l) => l.name == listName).color, 'plum');
    await tester.tap(_text(listName));
    await _waitFor(tester, _text('Bread'));

    // Another phone adds Milk; pulling down to refresh brings it in.
    await api.otherPhoneAdds(shared.householdId, shared.categoryId, 'milk');
    for (int attempt = 0; attempt < 5 && _text('Milk').evaluate().isEmpty; attempt++) {
      await tester.fling(find.byType(Scrollable).first, const Offset(0, 500), 1500);
      await tester.pump(const Duration(seconds: 2));
    }
    await _waitFor(tester, _text('Milk'));

    // A voice item arrives Uncategorised; this phone categorises it on-device and sends that back.
    await api.voiceAdds(shared.householdId, 'eggs');
    for (int attempt = 0; attempt < 5 && _text('Eggs').evaluate().isEmpty; attempt++) {
      await tester.fling(find.byType(Scrollable).first, const Offset(0, 500), 1500);
      await tester.pump(const Duration(seconds: 2));
    }
    await _waitFor(tester, _text('Eggs'));
    await _waitUntil(
        tester,
        () async => await api.categoryOf(shared.householdId, 'eggs') == '00000000-0001-0001-0001-000000000000',
        'the server to hold Dairy for the voice item');

    // An item added here reaches the server (and so the other phone).
    await _waitFor(tester, find.byKey(const Key('fm-add-item-bar-name')));
    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'butter');
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
    await _waitFor(tester, _text('Butter'));
    await _waitUntil(
        tester,
        () async => (await api.itemNames(shared.householdId)).map((String n) => n.toLowerCase()).contains('butter'),
        'the server to receive Butter from this phone');
    expect((await api.itemNames(shared.householdId)).map((String n) => n.toLowerCase()),
        containsAll(<String>['bread', 'milk', 'butter']));

    // A note and Strike-through set by the other phone arrive, and a refresh doesn't clear them (#127).
    await api.otherPhoneAnnotates(shared.householdId, 'bread', note: 'seeded');
    for (int attempt = 0; attempt < 2; attempt++) {
      await tester.fling(find.byType(Scrollable).first, const Offset(0, 500), 1500);
      await tester.pump(const Duration(seconds: 2));
    }
    await _waitUntil(tester, () async {
      final lists = await services.listRepository.getAllOrdered();
      final bread = lists.firstWhere((l) => l.name == listName).items.firstWhere((i) => i.name.toLowerCase() == 'bread');
      return bread.note == 'seeded' && bread.isStruck;
    }, "Bread's note and Strike-through to survive the sync");

    // Leaving takes the list off this phone at once and ends its membership.
    await tester.tap(find.byTooltip('List options'));
    await _waitFor(tester, find.text('Leave List'));
    await tester.tap(find.text('Leave List'));
    await _waitFor(tester, find.text('Yes, Leave List'));
    await tester.tap(find.text('Yes, Leave List'));
    await _waitUntil(
        tester,
        () async => (await services.listRepository.getAllOrdered()).every((l) => l.name != listName),
        'the list to be removed from this phone');
    await _waitFor(tester, find.text('You left "$listName".'));
    // The server is told behind the scenes, so it may hear a moment later.
    await _waitUntil(tester, () async {
      final (int status, Object? members) =
          await api.send('GET', '/households/${shared.householdId}/members?deviceId=$_otherDevice');
      return status == 200 && (members! as List<Object?>).length == 1;
    }, 'only the other phone to still be on the list');
  });

  // Spec 036: the real server refuses a phone whose secret it does not recognise. The list says so,
  // and Reconnect keeps every Item while taking a new identity.
  testWidgets('a phone the server no longer recognises is told so and can reconnect', (WidgetTester tester) async {
    final _Api api = _Api();
    final String listName = 'Rejected ${DateTime.now().millisecondsSinceEpoch % 100000}';
    final ({String householdId, String code, String categoryId}) shared = await api.startSharedList(listName, 'bread');

    final AppServices services = AppServices();
    await services.inviteService.redeemInvite(shared.code);
    await tester.pumpWidget(MaterialApp(home: RootShellPage(services: services)));
    await _waitFor(tester, _text(listName));

    // What a restore from an old backup leaves behind: the same device id, a different secret.
    final File identity = File('${(await getApplicationDocumentsDirectory()).path}/household.json');
    final Map<String, Object?> doc = (jsonDecode(await identity.readAsString()) as Map<Object?, Object?>).cast();
    final String oldDeviceId = doc['deviceId']! as String;
    await identity.writeAsString(jsonEncode(<String, Object?>{...doc, 'deviceSecret': newDeviceSecret()}));

    await tester.tap(_text(listName));
    await _waitFor(tester, find.byKey(const Key('shopping-list-rejected-banner')));
    expect(_text('Bread'), findsOneWidget);

    await tester.tap(find.byKey(const Key('shopping-list-rejected-reconnect')));
    await _waitFor(tester, find.byType(FmConfirmDialog));
    await tester.tap(find.descendant(of: find.byType(FmConfirmDialog), matching: find.text('Reconnect')));
    await _waitUntil(
        tester,
        () async => (await services.householdRepository.read()).deviceId != oldDeviceId,
        'the phone to take a new identity');

    final list = (await services.listRepository.getAllOrdered()).firstWhere((l) => l.name == listName);
    expect(list.householdId, isNull);
    expect(list.items.map((i) => i.name.toLowerCase()), contains('bread'));
  });
}
