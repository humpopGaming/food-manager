import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/categorisation_suggestion.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/outbox_record.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/categorisation_telemetry_service.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/outbox_repository.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import '../test_support.dart';

const String _dairy = '00000000-0001-0001-0001-000000000000';
const String _bakery = '00000000-0002-0002-0002-000000000000';
const String _frozen = '00000000-0005-0005-0005-000000000000';
const String _mine = 'a-category-the-user-made';

class _Sink implements AnalyticsSink {
  final List<({String name, Map<String, Object?> params})> events = <({String name, Map<String, Object?> params})>[];

  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async =>
      events.add((name: name, params: parameters));

  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

Category _category(String id) => Category(id: id, name: 'Name of $id', isSystemDefault: false, createdAt: DateTime.utc(2026));

class _Harness {
  _Harness._(this.lists, this.repo, this.listId);

  static Future<_Harness> create() async {
    final ListRepository lists = ListRepository();
    final String listId = (await lists.getAllOrdered()).first.id;
    return _Harness._(lists, ShoppingListRepository(listId: listId, listRepository: lists), listId);
  }

  final ListRepository lists;
  final ShoppingListRepository repo;
  final String listId;
  final _Sink sink = _Sink();
  final SettingsService settings = SettingsService();
  late final AnalyticsService analytics = AnalyticsService(settingsService: settings, sink: sink);
  final OutboxRepository outbox = OutboxRepository();
  DateTime now = DateTime.utc(2026, 3, 1, 12);
  Duration window = const Duration(minutes: 2);
  int enqueued = 0;

  late CategorisationTelemetryService service = build();

  CategorisationTelemetryService build() => CategorisationTelemetryService(
        analytics: analytics,
        settings: settings,
        outbox: outbox,
        listRepository: lists,
        categories: () async => <Category>[
          _category(_dairy),
          _category(_bakery),
          _category(_frozen),
          _category(_mine),
          _category(kUncategorizedId),
        ],
        correctionCount: () async => 3,
        appVersion: () async => '0.1.057+1',
        observationWindow: window,
        now: () => now,
        onEnqueued: () => enqueued++,
      );

  Future<ShoppingItem> add(
    String name, {
    String categoryId = _dairy,
    AddPath addPath = AddPath.typed,
  }) async {
    final ShoppingItem item =
        await repo.add(ShoppingItem(id: '', name: name, categoryId: categoryId, createdAt: now, updatedAt: now));
    await service.itemAdded(listId, item, result(categoryId), addPath: addPath);
    return item;
  }

  CategorisationResult result(String categoryId) => CategorisationResult(
        categoryId: categoryId,
        similarity: categoryId == kUncategorizedId ? 0.41 : 0.8123,
        margin: 0.33,
        source: SuggestionSource.seed,
        nearestCategoryId: categoryId == kUncategorizedId ? _bakery : categoryId,
        exactSeedMatch: false,
        modelSha: '0a1b2c3d4e5f',
        seedSha: 'abcdef012345',
      );

  Future<void> move(ShoppingItem item, String to) async {
    final String from = item.categoryId;
    item.categoryId = to;
    await repo.update(item);
    await service.itemMoved(listId, item, fromCategoryId: from, toCategoryId: to);
  }

  Future<List<Map<String, dynamic>>> queued([String type = 'categorisation-outcome']) async => <Map<String, dynamic>>[
        for (final OutboxRecord r in await outbox.list())
          if (r.type == type) r.payload,
      ];

  Future<CategorisationSuggestion?> stored(String itemId) async =>
      (await repo.getAll()).firstWhere((ShoppingItem i) => i.id == itemId).suggestion;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Harness h;

  setUp(() async {
    await createTempDocumentsDir();
    h = await _Harness.create();
  });

  tearDown(() => h.service.dispose());

  test('an added Item stores its suggestion and records nothing until the window passes', () async {
    final ShoppingItem item = await h.add('Milk');

    final CategorisationSuggestion s = (await h.stored(item.id))!;
    expect(s.state, SuggestionState.pending);
    expect(s.categoryKey, 'dairy');
    expect(s.addedAt, h.now);
    expect(await h.queued(), isEmpty);
    expect(h.sink.events, isEmpty);
  });

  test('a later write of the Item does not lose or rewind its suggestion', () async {
    final ShoppingItem item = await h.add('Milk');
    final ShoppingItem stale = item.copyWith()..suggestion = null;

    await h.repo.update(stale);
    expect((await h.stored(item.id))!.state, SuggestionState.pending);
    await h.repo.saveAll(<ShoppingItem>[stale.copyWith()..suggestion = null]);
    expect((await h.stored(item.id))!.state, SuggestionState.pending);
  });

  test('not sure is recorded at once, with the exact payload of the contract', () async {
    await h.add('Widget', categoryId: kUncategorizedId);

    expect((await h.queued()).single, <String, dynamic>{
      'schema': 1,
      'outcome': 'not_sure',
      'source': 'seed',
      'similarity': 0.4,
      'margin': 0.35,
      'exactSeedMatch': false,
      'modelSha': '0a1b2c3d4e5f',
      'seedSha': 'abcdef012345',
      'addPath': 'typed',
      'suggestedKey': 'uncategorised',
      'nearestKey': 'bakery',
      'categoriesBucket': '1-5',
      'correctionsBucket': '1-10',
      'secondsSinceAdd': 0,
      'appVersion': '0.1.057+1',
    });
    expect(h.sink.events.single.name, 'categorisation_outcome');
    expect(h.sink.events.single.params['outcome'], 'not_sure');
    expect(h.sink.events.single.params['confidence_bucket'], 'low');
    expect(h.sink.events.single.params['nearest'], 'bakery');
    expect(h.enqueued, 1);
  });

  test('only not sure names a nearest Category, and only when there was one', () async {
    final ShoppingItem item = await h.add('Milk');
    await h.move(item, _mine);
    final ShoppingItem unknown =
        await h.repo.add(ShoppingItem(id: '', name: 'Qzxv', categoryId: kUncategorizedId, createdAt: h.now, updatedAt: h.now));
    await h.service.itemAdded(
      h.listId,
      unknown,
      const CategorisationResult(
        categoryId: kUncategorizedId,
        similarity: 0,
        margin: 0,
        source: SuggestionSource.none,
        nearestCategoryId: null,
        exactSeedMatch: false,
        modelSha: 'unknown',
        seedSha: 'unknown',
      ),
    );

    final List<Map<String, dynamic>> sent = await h.queued();
    expect(<Object?>[for (final Map<String, dynamic> p in sent) p['outcome']], <String>['corrected', 'not_sure']);
    for (final Map<String, dynamic> p in sent) {
      expect(p.containsKey('nearestKey'), isFalse);
    }
    expect(h.sink.events.where((e) => e.params.containsKey('nearest')), isEmpty);
  });

  test('a move inside the window records corrected, with from and to keys', () async {
    final ShoppingItem item = await h.add('Milk');
    h.now = h.now.add(const Duration(seconds: 30));

    await h.move(item, _mine);

    final Map<String, dynamic> p = (await h.queued()).single;
    expect(p['outcome'], 'corrected');
    expect(p['fromKey'], 'dairy');
    expect(p['toKey'], 'custom');
    expect(p['secondsSinceAdd'], 30);
    expect(p.toString(), isNot(contains('Milk')));
    expect(p.toString(), isNot(contains(_mine)));
    expect(h.sink.events.single.params['chosen'], 'custom');
    expect((await h.stored(item.id))!.state, SuggestionState.moved);
  });

  test('the window passing with no move records accepted once', () async {
    h.window = const Duration(milliseconds: 100);
    h.service = h.build();
    final ShoppingItem item = await h.add('Milk');
    h.now = h.now.add(const Duration(milliseconds: 100));

    await Future<void>.delayed(const Duration(milliseconds: 600));
    await h.service.start();

    expect((await h.queued()).single['outcome'], 'accepted');
    expect((await h.stored(item.id))!.state, SuggestionState.resolved);
  });

  test('after a restart, start() resolves an expired suggestion once', () async {
    final ShoppingItem item = await h.add('Milk');
    h.service.dispose();
    h.now = h.now.add(const Duration(hours: 1));

    h.service = h.build();
    await h.service.start();
    await h.service.start();

    expect((await h.queued()).single['outcome'], 'accepted');
    expect((await h.stored(item.id))!.state, SuggestionState.resolved);
  });

  test('the first move of a resolved Item is a late_correction; a second records nothing', () async {
    final ShoppingItem item = await h.add('Milk');
    h.now = h.now.add(const Duration(hours: 1));
    await h.service.start();

    await h.move(item, _frozen);
    await h.move(item, _bakery);

    final List<Map<String, dynamic>> queued = await h.queued();
    expect(queued.map((Map<String, dynamic> p) => p['outcome']), <String>['accepted', 'late_correction']);
    expect(queued.last['fromKey'], 'dairy');
    expect(queued.last['toKey'], 'frozen');
    expect(queued.last['secondsSinceAdd'], 3600);
    expect(h.sink.events.last.name, 'late_correction');
  });

  test('a move after the window, before the timer ran, is accepted then late_correction', () async {
    final ShoppingItem item = await h.add('Milk');
    h.now = h.now.add(const Duration(minutes: 3));

    await h.move(item, _frozen);

    expect((await h.queued()).map((Map<String, dynamic> p) => p['outcome']), <String>['accepted', 'late_correction']);
  });

  test('filing a not-sure Item is a late_correction from uncategorised', () async {
    final ShoppingItem item = await h.add('Widget', categoryId: kUncategorizedId);

    await h.move(item, _bakery);

    final Map<String, dynamic> p = (await h.queued()).last;
    expect(p['outcome'], 'late_correction');
    expect(p['fromKey'], 'uncategorised');
    expect(p['toKey'], 'bakery');
    expect((await h.stored(item.id))!.state, SuggestionState.filed);
  });

  test('a move away from somewhere the suggestion did not put it records nothing', () async {
    final ShoppingItem item = await h.add('Milk');
    // A Category deletion (or another member) moved it: not this user moving the suggestion.
    await h.repo.reassignCategory(from: _dairy, to: kUncategorizedId);
    item.categoryId = kUncategorizedId;

    await h.move(item, _bakery);

    expect(await h.queued(), isEmpty);
    expect((await h.stored(item.id))!.state, SuggestionState.pending);
  });

  test('an Item from before this feature records nothing', () async {
    final ShoppingItem item = await h.repo
        .add(ShoppingItem(id: '', name: 'Old', categoryId: _dairy, createdAt: h.now, updatedAt: h.now));

    await h.move(item, _frozen);
    await h.service.itemDiscarded(h.listId, item);

    expect(await h.queued(), isEmpty);
  });

  test('deleting an Item inside the window still counts it as accepted, as before', () async {
    final ShoppingItem item = await h.add('Milk');

    await h.service.itemDiscarded(h.listId, item);
    await h.repo.delete(item.id);

    expect((await h.queued()).single['outcome'], 'accepted');
  });

  // The page's real order: the call is left unawaited and the Delete is saved straight after it.
  test('a Delete saved straight after, not waiting for telemetry, still records accepted', () async {
    final ShoppingItem item = await h.add('Milk');

    final Future<void> recorded = h.service.itemDiscarded(h.listId, item);
    await h.repo.delete(item.id);
    await recorded;

    expect((await h.queued()).single['outcome'], 'accepted');
    expect(item.suggestion!.state, SuggestionState.resolved, reason: 'an undo keeps what was recorded');
  });

  test('deleting several Items at once records each, before any of them goes', () async {
    final ShoppingItem milk = await h.add('Milk');
    final ShoppingItem cheese = await h.add('Cheese');

    final Future<void> recorded = h.service.itemsDiscarded(h.listId, <ShoppingItem>[milk, cheese]);
    await h.repo.delete(milk.id);
    await h.repo.delete(cheese.id);
    await recorded;

    expect((await h.queued()).map((Map<String, dynamic> p) => p['outcome']), <String>['accepted', 'accepted']);
  });

  test('a Delete is not held up or blocked when telemetry fails', () async {
    final List<String> errors = <String>[];
    h.service = CategorisationTelemetryService(
      analytics: h.analytics,
      settings: h.settings,
      outbox: h.outbox,
      listRepository: h.lists,
      categories: () async => throw StateError('no categories'),
      correctionCount: () async => 0,
      onError: (Object e, StackTrace? s, String area) => errors.add(area),
    );
    final ShoppingItem item = await h.add('Milk');

    final Future<void> recorded = h.service.itemDiscarded(h.listId, item);
    await h.repo.delete(item.id);
    await recorded;

    expect(await h.repo.getAll(), isEmpty);
    expect(errors, <String>['categorization.telemetry']);
  });

  test('a list deleted inside the window is not an error, for its timers or a late move', () async {
    final List<String> errors = <String>[];
    h.service = CategorisationTelemetryService(
      analytics: h.analytics,
      settings: h.settings,
      outbox: h.outbox,
      listRepository: h.lists,
      categories: () async => <Category>[],
      correctionCount: () async => 0,
      observationWindow: const Duration(milliseconds: 100),
      onError: (Object e, StackTrace? s, String area) => errors.add(area),
    );
    final ShoppingItem item = await h.add('Milk');

    // Deleted elsewhere (another member), so nothing told the service first.
    await h.lists.delete(h.listId);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await h.service.itemMoved(h.listId, item, fromCategoryId: _dairy, toCategoryId: _frozen);
    await h.service.itemStruck(h.listId, item);
    await h.service.itemDiscarded(h.listId, item);

    expect(errors, isEmpty);
    expect(await h.queued(), isEmpty);
  });

  test('a voice Item left Uncategorised records not_sure once, however often it is retried', () async {
    final ShoppingItem item = await h.add('Widget', categoryId: kUncategorizedId, addPath: AddPath.voiceSync);
    await h.service.itemAdded(h.listId, item, h.result(kUncategorizedId), addPath: AddPath.voiceSync);
    expect(await h.queued(), hasLength(1));

    // Filed by a later sync (e.g. after the user's corrections taught it).
    await h.service.itemAdded(h.listId, item, h.result(_dairy), addPath: AddPath.voiceSync);
    expect((await h.stored(item.id))!.state, SuggestionState.pending);
    expect((await h.stored(item.id))!.categoryKey, 'dairy');
  });

  group('sharing Item names', () {
    Future<List<Map<String, dynamic>>> names() => h.queued('categorisation-shared-name');

    setUp(() => h.service.setShareNames(true));

    test('the first move of a categorised Item shares its current name as corrected', () async {
      final ShoppingItem item = await h.add('Oat Milk 2L');
      item.name = 'Oat\u200B Milk 1L ';

      await h.move(item, _mine);
      await h.move(item, _frozen);

      expect((await names()).single, <String, dynamic>{
        'schema': 1,
        'name': 'Oat Milk 1L',
        'outcome': 'corrected',
        'fromKey': 'dairy',
        'toKey': 'custom',
        'similarity': 0.8,
        'source': 'seed',
        'exactSeedMatch': false,
        'modelSha': '0a1b2c3d4e5f',
        'seedSha': 'abcdef012345',
        'addPath': 'typed',
        'appVersion': '0.1.057+1',
      });
    });

    test('a move after the window still shares a corrected name', () async {
      final ShoppingItem item = await h.add('Milk');
      h.now = h.now.add(const Duration(hours: 1));
      await h.service.start();

      await h.move(item, _frozen);

      expect((await names()).single['outcome'], 'corrected');
    });

    test('the first filing of a not-sure Item shares not_sure_filed', () async {
      final ShoppingItem item = await h.add('Zorbo bar', categoryId: kUncategorizedId);

      await h.move(item, _bakery);
      await h.service.itemStruck(h.listId, item);

      final Map<String, dynamic> p = (await names()).single;
      expect(p['name'], 'Zorbo bar');
      expect(p['outcome'], 'not_sure_filed');
      expect(p['fromKey'], 'uncategorised');
      expect(p['toKey'], 'bakery');
    });

    test('striking through a still-Uncategorised not-sure Item shares unfiled, once', () async {
      final ShoppingItem item = await h.add("Grandma's pills", categoryId: kUncategorizedId);

      await h.service.itemStruck(h.listId, item);
      await h.service.itemStruck(h.listId, item);
      await h.service.itemDiscarded(h.listId, item);

      final Map<String, dynamic> p = (await names()).single;
      expect(p['name'], "Grandma's pills");
      expect(p['outcome'], 'unfiled');
      expect(p['fromKey'], 'uncategorised');
      expect(p.containsKey('toKey'), isFalse);
    });

    test('filing it afterwards is still a late_correction but shares nothing more', () async {
      final ShoppingItem item = await h.add('Widget', categoryId: kUncategorizedId);
      await h.service.itemStruck(h.listId, item);

      await h.move(item, _bakery);

      expect((await h.queued()).last['outcome'], 'late_correction');
      expect((await names()).single['outcome'], 'unfiled');
    });

    test('deleting a not-sure Item shares unfiled', () async {
      final ShoppingItem item = await h.add('Vvkq', categoryId: kUncategorizedId);

      await h.service.itemDiscarded(h.listId, item);

      expect((await names()).single['outcome'], 'unfiled');
    });

    test('deleting a not-sure Item shares unfiled although the Delete does not wait', () async {
      final ShoppingItem item = await h.add('Vvkq', categoryId: kUncategorizedId);

      final Future<void> recorded = h.service.itemDiscarded(h.listId, item);
      await h.repo.delete(item.id);
      await recorded;

      expect((await names()).single['outcome'], 'unfiled');
      expect(item.suggestion!.state, SuggestionState.unfiled, reason: 'an undo must not share it again');
    });

    test('striking through a categorised Item shares nothing and resolves nothing', () async {
      final ShoppingItem item = await h.add('Milk');

      await h.service.itemStruck(h.listId, item);

      expect(await names(), isEmpty);
      expect((await h.stored(item.id))!.state, SuggestionState.pending);
    });

    test('works with analytics off', () async {
      await h.analytics.setEnabled(false);
      final ShoppingItem item = await h.add('Milk');

      await h.move(item, _frozen);

      expect((await names()).single['name'], 'Milk');
      expect(await h.queued(), isEmpty);
    });

    test('turning sharing off removes what is queued and shares no more', () async {
      final ShoppingItem item = await h.add('Milk');
      await h.move(item, _frozen);

      await h.service.setShareNames(false);
      final ShoppingItem other = await h.add('Widget', categoryId: kUncategorizedId);
      await h.service.itemStruck(h.listId, other);
      await h.move(other, _bakery);

      expect(await names(), isEmpty);
      expect((await h.queued()).last['outcome'], 'late_correction');
    });
  });

  test('with sharing off (the default) no name is queued', () async {
    final ShoppingItem item = await h.add('Milk');
    await h.move(item, _frozen);
    final ShoppingItem other = await h.add('Widget', categoryId: kUncategorizedId);
    await h.service.itemStruck(h.listId, other);

    expect(await h.queued('categorisation-shared-name'), isEmpty);
  });

  group('analytics off', () {
    test('nothing is recorded or queued, now or after it is turned back on', () async {
      await h.analytics.setEnabled(false);
      final ShoppingItem item = await h.add('Widget', categoryId: kUncategorizedId);
      final ShoppingItem milk = await h.add('Milk');
      await h.analytics.setEnabled(true);
      h.now = h.now.add(const Duration(hours: 1));
      await h.service.start();
      await h.move(item, _bakery);
      await h.move(milk, _frozen);

      expect(await h.queued(), isEmpty);
      expect(h.sink.events, isEmpty);
    });

    test('pending outcomes are dropped when it is turned off mid-window', () async {
      final ShoppingItem item = await h.add('Milk');
      await h.analytics.setEnabled(false);
      await h.analytics.setEnabled(true);
      h.now = h.now.add(const Duration(hours: 1));
      await h.service.start();

      expect(await h.queued(), isEmpty);
      expect((await h.stored(item.id))!.state, SuggestionState.resolved);
    });
  });
}
