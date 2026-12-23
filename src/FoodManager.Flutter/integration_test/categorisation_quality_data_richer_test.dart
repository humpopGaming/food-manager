import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/pages/settings_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/hold_to_edit.dart';

/// Spec 033 (categorisation quality data) device suite, one `testWidgets` per
/// `specs/033-categorisation-quality-data-richer/quickstart.md` scenario 1-8.
///
/// Runs against the branch API started locally in Development (JSON store and
/// `/dev/categorisation/*`), never the dev or prod AWS API:
///
/// ```powershell
/// flutter test --flavor dev integration_test/categorisation_quality_data_richer_test.dart `
///   --dart-define=API_BASE_URL=https://10.0.2.2:5001
/// ```
///
/// Scenario 8 also has a host half (the report script), run by `deploy/test-all.ps1`.

const String _apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'https://10.0.2.2:5001');

const String _produceId = '00000000-0000-0000-0000-000000000000';
const String _frozenId = '00000000-0005-0005-0005-000000000000';
const String _snacksId = '00000000-0007-0007-0007-000000000000';

/// Long enough to move an Item inside the window, short enough to wait it out.
const Duration _window = Duration(seconds: 8);

Future<({int status, String body})> _http(String method, String path, [Object? json]) async {
  final HttpClient client = HttpClient()..badCertificateCallback = (_, __, ___) => true;
  try {
    final HttpClientRequest request = await client.openUrl(method, Uri.parse('$_apiBaseUrl$path'));
    if (json != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(json)));
    }
    final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 20));
    return (status: response.statusCode, body: await utf8.decodeStream(response));
  } finally {
    client.close(force: true);
  }
}

class _Export {
  _Export(this.outcomes, this.names);
  final List<Map<String, dynamic>> outcomes;
  final List<Map<String, dynamic>> names;

  List<Map<String, dynamic>> outcome(String kind) =>
      outcomes.where((Map<String, dynamic> o) => o['outcome'] == kind).toList();
  Map<String, dynamic> name(String text) => names.singleWhere((Map<String, dynamic> n) => n['name'] == text);
}

Future<_Export> _export() async {
  final ({int status, String body}) r = await _http('GET', '/dev/categorisation/export?days=2');
  expect(r.status, 200, reason: 'the branch API must be running locally in Development');
  final Map<String, dynamic> json = jsonDecode(r.body) as Map<String, dynamic>;
  List<Map<String, dynamic>> list(String key) => (json[key] as List<dynamic>).cast<Map<String, dynamic>>();
  return _Export(list('outcomes'), list('sharedNames'));
}

Future<void> _reset() async {
  expect((await _http('POST', '/dev/categorisation/reset')).status, 204);
}

/// Seam for "no connection": the telemetry HTTP client fails the way a phone with no signal does.
class _Network {
  bool offline = false;
  HttpClient client() => offline ? throw const SocketException('offline (test)') : HttpClient();
}

AppServices _services([_Network? network]) => AppServices(
      categorisationObservationWindow: _window,
      telemetryHttpOverride: network?.client,
    );

Future<void> _boot(WidgetTester tester, AppServices services) async {
  await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: RootShellPage(services: services)));
  await services.startTelemetry();
  addTearDown(() {
    services.categorisationTelemetryService.dispose();
    services.categorisationTelemetrySender.dispose();
  });
  await tester.pump(const Duration(seconds: 1));
}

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
    if (DateTime.now().isAfter(deadline)) throw TestFailure('Timed out waiting for $finder to go');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpFor(WidgetTester tester, Duration duration) async {
  final DateTime end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _waitFor(tester, finder);
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _openList(WidgetTester tester) async {
  await _tap(tester, find.text('My List'));
  await _waitFor(tester, find.byKey(const Key('fm-add-item-bar-name')));
}

Finder _item(String name) => find.text(name, findRichText: true);

Future<void> _addItem(WidgetTester tester, String typed, [String? shownAs]) async {
  await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), typed);
  await tester.pump();
  await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
  await _waitFor(tester, _item(shownAs ?? typed[0].toUpperCase() + typed.substring(1)));
  await tester.pump(const Duration(milliseconds: 800));
}

Future<void> _openEditSheet(WidgetTester tester, String name) async {
  await _waitFor(tester, _item(name));
  for (int attempt = 1; find.byKey(const Key('fm-edit-item-sheet')).evaluate().isEmpty; attempt++) {
    if (attempt > 3) throw TestFailure('Holding $name never opened the edit sheet');
    await tester.ensureVisible(_item(name));
    await holdToEdit(tester, _item(name));
    await _pumpFor(tester, const Duration(milliseconds: 700));
  }
}

Future<void> _move(WidgetTester tester, String name, String categoryId) async {
  await _openEditSheet(tester, name);
  await _tap(tester, find.byKey(const Key('fm-edit-item-category-button')));
  await _tap(tester, find.byKey(Key('fm-edit-item-category-option-$categoryId')));
  await _tap(tester, find.byKey(const Key('fm-edit-item-save')));
  await _pumpFor(tester, const Duration(seconds: 1));
}

Future<void> _delete(WidgetTester tester, String name) async {
  await _openEditSheet(tester, name);
  await _tap(tester, find.byKey(const Key('fm-edit-item-delete')));
  await _pumpFor(tester, const Duration(seconds: 1));
}

Future<void> _strike(WidgetTester tester, String name) async {
  // The toast after an add floats over the last rows for a few seconds and would take the tap.
  await _waitForGone(tester, find.textContaining('Sorted into'));
  await _tap(tester, _item(name));
  await _pumpFor(tester, const Duration(seconds: 1));
  final FmListRow row = tester.widget(find.ancestor(of: _item(name), matching: find.byType(FmListRow)));
  expect(row.struck, isTrue, reason: 'the tap on $name did not strike it through');
}

Finder _tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

/// Settings -> the Food Manager card -> "Help improve categorisation", then back to the My Lists tab
/// (which still shows the list, if one was open). [whileOnAboutPage] runs with the toggle changed.
Future<void> _toggleSharing(WidgetTester tester, {Future<void> Function()? whileOnAboutPage}) async {
  await _tap(tester, _tab('Settings'));
  final Finder about = find.byKey(const Key('settings-about-card'));
  // The page's own list: the invite code field further up is a Scrollable too.
  await tester.scrollUntilVisible(about, 300,
      scrollable: find.descendant(of: find.byType(SettingsPage), matching: find.byType(Scrollable)).first);
  await _tap(tester, about);
  await _tap(tester, find.byKey(const Key('about-share-names')));
  await _pumpFor(tester, const Duration(seconds: 1)); // the switch and its ripple
  await whileOnAboutPage?.call();
  await _tap(tester, find.byTooltip('Back'));
  await _tap(tester, _tab('My Lists'));
}

/// Flushes until the server's export satisfies [done].
Future<_Export> _delivered(WidgetTester tester, AppServices services, bool Function(_Export) done) async {
  final DateTime deadline = DateTime.now().add(const Duration(seconds: 30));
  while (true) {
    await services.categorisationTelemetrySender.flush();
    final _Export e = await _export();
    if (done(e)) return e;
    if (DateTime.now().isAfter(deadline)) {
      throw TestFailure('Server never had the expected records: ${e.outcomes} ${e.names}');
    }
    await _pumpFor(tester, const Duration(milliseconds: 500));
  }
}

Future<int> _queued(AppServices services, String type) async =>
    (await services.outboxRepository.list()).where((r) => r.type == type).length;

void main() {
  final IntegrationTestWidgetsFlutterBinding binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // A tap that lands on something else fails there, not later as a record that never arrived.
  WidgetController.hitTestWarningShouldBeFatal = true;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final Directory root = await getTemporaryDirectory();
    PathProviderPlatform.instance = _FreshDirPathProvider(await root.createTemp('fm_catq_'));
    await _reset();
  });

  testWidgets('S1 an outcome with details reaches the server', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final AppServices services = _services();
    await _boot(tester, services);
    await _openList(tester);
    await _addItem(tester, 'milk');
    await _pumpFor(tester, _window);

    final _Export e = await _delivered(tester, services, (_Export e) => e.outcomes.isNotEmpty);
    await binding.takeScreenshot('s1-accepted');
    final Map<String, dynamic> o = e.outcomes.single;
    expect(o['outcome'], 'accepted');
    expect(o['source'], isIn(<String>['seed', 'category_name']));
    final double steps = (o['similarity'] as num).toDouble() * 20;
    expect((steps - steps.round()).abs(), lessThan(1e-9));
    expect(o['modelSha'], matches(r'^[0-9a-f]{12}$'));
    expect(o['seedSha'], matches(r'^[0-9a-f]{12}$'));
    expect(o['addPath'], 'typed');
    expect(o['suggestedKey'], 'dairy');
    expect(o.containsKey('name'), isFalse);
    expect(e.names, isEmpty);
  });

  testWidgets('S2 an Item left Uncategorised records not_sure', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final AppServices services = _services();
    await _boot(tester, services);
    await _openList(tester);
    await _addItem(tester, 'qzxv');

    final _Export e = await _delivered(tester, services, (_Export e) => e.outcomes.isNotEmpty);
    await binding.takeScreenshot('s2-not-sure');
    expect(e.outcomes.single['outcome'], 'not_sure');
    expect(e.outcomes.single['suggestedKey'], 'uncategorised');
    expect(e.outcomes.single['nearestKey'], allOf(isA<String>(), isNot('uncategorised')));
  });

  testWidgets('S3 a correction, and a late correction after a restart', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final AppServices first = _services();
    await _boot(tester, first);
    await _openList(tester);
    await _addItem(tester, 'bread');
    await _move(tester, 'Bread', _frozenId);
    await _addItem(tester, 'cheese');
    await _pumpFor(tester, _window);
    _Export e = await _delivered(tester, first, (_Export e) => e.outcomes.length >= 2);
    expect(e.outcome('corrected').single['fromKey'], 'bakery');
    expect(e.outcome('corrected').single['toKey'], 'frozen');
    expect(e.outcome('accepted'), hasLength(1));
    await binding.takeScreenshot('s3-corrected');
    first.categorisationTelemetryService.dispose();
    first.categorisationTelemetrySender.dispose();

    // Restart: new services reading the same files.
    await tester.pumpWidget(const SizedBox());
    final AppServices second = _services();
    await _boot(tester, second);
    await _openList(tester);
    await _move(tester, 'Cheese', _produceId);
    e = await _delivered(tester, second, (_Export e) => e.outcome('late_correction').isNotEmpty);
    expect(e.outcome('late_correction').single['fromKey'], 'dairy');
    expect(e.outcome('late_correction').single['toKey'], 'produce');
    await binding.takeScreenshot('s3-late-correction');

    await _move(tester, 'Cheese', _frozenId);
    await second.categorisationTelemetrySender.flush();
    expect((await _export()).outcomes, hasLength(3), reason: 'a second move records nothing');
  });

  testWidgets('S4 sharing off: no Item name leaves the device', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final AppServices services = _services();
    await _boot(tester, services);
    await _openList(tester);
    await _addItem(tester, 'bread');
    await _move(tester, 'Bread', _frozenId);
    await _addItem(tester, 'qzxv');
    await _move(tester, 'Qzxv', _snacksId);
    await _addItem(tester, 'vvkq');
    await _delete(tester, 'Vvkq');

    final _Export e = await _delivered(tester, services, (_Export e) => e.outcomes.length >= 4);
    await binding.takeScreenshot('s4-sharing-off');
    expect(e.names, isEmpty);
    final String payloads = jsonEncode(e.outcomes).toLowerCase();
    for (final String typed in <String>['bread', 'qzxv', 'vvkq']) {
      expect(payloads, isNot(contains(typed)));
    }
  });

  testWidgets('S5 sharing on: the exact typed name for all three cases', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final AppServices services = _services();
    await _boot(tester, services);
    // The evidence for the toggle and its wording.
    await _toggleSharing(tester, whileOnAboutPage: () async {
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('about-share-names'))).value, isTrue);
      await binding.takeScreenshot('s5-about-sharing-on');
    });
    await _openList(tester);
    await _addItem(tester, 'Oat Milk 2L');
    await _move(tester, 'Oat Milk 2L', _frozenId);
    await _addItem(tester, 'Zorbo bar');
    await _move(tester, 'Zorbo bar', _snacksId);
    await _addItem(tester, "Grandma's pills");
    await _strike(tester, "Grandma's pills");

    final _Export e = await _delivered(tester, services, (_Export e) => e.names.length >= 3);
    await binding.takeScreenshot('s5-shared');
    expect(e.names, hasLength(3));
    expect(e.name('Oat Milk 2L')['outcome'], 'corrected');
    expect(e.name('Oat Milk 2L')['fromKey'], 'dairy');
    expect(e.name('Oat Milk 2L')['toKey'], 'frozen');
    expect(e.name('Zorbo bar')['outcome'], 'not_sure_filed');
    expect(e.name('Zorbo bar')['toKey'], 'snacks');
    expect(e.name("Grandma's pills")['outcome'], 'unfiled');
    expect(e.name("Grandma's pills")['toKey'], isNull);
  });

  testWidgets('S6 offline records queue silently and arrive when back online', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final _Network network = _Network()..offline = true;
    final AppServices services = _services(network);
    await _boot(tester, services);
    await _toggleSharing(tester);
    await _openList(tester);
    await _addItem(tester, 'bread');
    await _move(tester, 'Bread', _frozenId);
    await _addItem(tester, 'qzxv');
    await services.categorisationTelemetrySender.flush();

    expect((await _export()).outcomes, isEmpty);
    expect((await _export()).names, isEmpty);
    expect(await _queued(services, 'categorisation-outcome'), 2);
    expect(await _queued(services, 'categorisation-shared-name'), 1);
    expect(find.byType(SnackBar), findsNothing);
    await binding.takeScreenshot('s6-offline');

    network.offline = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpFor(tester, const Duration(seconds: 3));
    final _Export e = await _delivered(tester, services, (_Export e) => e.outcomes.length >= 2 && e.names.isNotEmpty);
    expect(e.outcomes, hasLength(2));
    expect(e.names, hasLength(1));
    await binding.takeScreenshot('s6-back-online');
  });

  testWidgets('S7 turning sharing off purges queued names', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final _Network network = _Network()..offline = true;
    final AppServices services = _services(network);
    await _boot(tester, services);
    await _toggleSharing(tester);
    await _openList(tester);
    await _addItem(tester, 'bread');
    await _move(tester, 'Bread', _frozenId);
    await _addItem(tester, 'qzxv');
    await _move(tester, 'Qzxv', _snacksId);
    expect(await _queued(services, 'categorisation-shared-name'), 2);

    await _toggleSharing(tester);
    expect(await _queued(services, 'categorisation-shared-name'), 0);
    await binding.takeScreenshot('s7-sharing-off');

    network.offline = false;
    final _Export e = await _delivered(tester, services, (_Export e) => e.outcomes.length >= 3);
    expect(e.names, isEmpty);
  });

  testWidgets('S8 the report source holds outcomes and names from two senders', (WidgetTester tester) async {
    await binding.convertFlutterSurfaceToImage();
    final AppServices services = _services();
    await _boot(tester, services);
    await _toggleSharing(tester);
    await _openList(tester);
    await _addItem(tester, 'Oat Milk 2L');
    await _move(tester, 'Oat Milk 2L', _frozenId);
    _Export e = await _delivered(tester, services, (_Export e) => e.names.isNotEmpty && e.outcomes.isNotEmpty);

    final Map<String, dynamic> mine = e.name('Oat Milk 2L');
    final ({int status, String body}) seeded = await _http('POST', '/dev/categorisation/seed', <String, Object?>{
      for (final String k in <String>[
        'name', 'outcome', 'fromKey', 'toKey', 'similarity', 'source', 'exactSeedMatch', 'modelSha', 'seedSha', 'addPath', 'appVersion', //
      ])
        k: mine[k],
      'schema': 1,
      'senderHash': '0000000000000001',
    });
    expect(seeded.status, 201);

    e = await _export();
    await binding.takeScreenshot('s8-two-senders');
    expect(e.outcomes, isNotEmpty);
    expect(e.names.map((Map<String, dynamic> n) => n['senderHash']).toSet(), hasLength(2));
  });
}

class _FreshDirPathProvider extends PathProviderPlatform {
  _FreshDirPathProvider(this._dir);
  final Directory _dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => _dir.path;

  @override
  Future<String?> getTemporaryPath() async => _dir.path;
}
