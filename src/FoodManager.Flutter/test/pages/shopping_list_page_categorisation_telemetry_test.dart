import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/settings_service.dart';

import '../support/hold_to_edit.dart';
import '../test_support.dart';

/// "No embedding available": every added Item is not sure, so it starts Uncategorised.
class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

const String _dairyId = '00000000-0001-0001-0001-000000000000';

// Spec 033: the page tells CategorisationTelemetryService about adds and moves, and never waits for
// the network. One test per file (settleRealIOUntil, test_support.dart).
void main() {
  late Directory documents;
  setUp(() async => documents = await createTempDocumentsDir());

  testWidgets('add, edit-sheet move and drag move are all recorded while offline', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices(
        embedder: _NullEmbedder(),
        telemetryHttpOverride: () => throw const SocketException('offline'),
      );
      list = (await services.listRepository.getAllOrdered()).first;
      final DateTime now = DateTime.now().toUtc();
      await services.shoppingListRepositoryFor(list).add(
          ShoppingItem(id: '', name: 'Cheese', categoryId: _dairyId, createdAt: now, updatedAt: now));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    // Read synchronously: the app's own writes are in the fake-time zone, so no real I/O here.
    List<String> outcomes() {
      final File file = File('${documents.path}/outbox.json');
      if (!file.existsSync()) return <String>[];
      return <String>[
        for (final dynamic r in (jsonDecode(file.readAsStringSync()) as Map<String, dynamic>)['records'] as List<dynamic>)
          if (r['type'] == 'categorisation-outcome') '${r['payload']['outcome']}:${r['payload']['toKey']}',
      ];
    }

    Future<void> add(String name) async {
      await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), name);
      await tester.pump();
      await tester.tap(find.byKey(const Key('fm-add-item-bar-submit')));
      await tester.pump();
    }

    await add('Widget');
    await settleRealIOUntil(tester, () => outcomes().length == 1);
    await add('Gadget');
    await settleRealIOUntil(tester, () => outcomes().length == 2);
    expect(outcomes(), <String>['not_sure:null', 'not_sure:null']);

    // Edit sheet: file Widget under Dairy.
    await holdToEdit(tester, find.text('Widget'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-edit-item-category-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-edit-item-category-option-$_dairyId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm-edit-item-save')));
    await tester.pumpAndSettle();
    await settleRealIOUntil(tester, () => outcomes().length == 3);
    expect(outcomes().last, 'late_correction:dairy');

    // Drag: move Gadget down onto Cheese, in Dairy.
    final Offset from = tester.getCenter(find.text('Gadget'));
    final Offset to = tester.getCenter(find.text('Cheese'));
    final TestGesture gesture = await tester.startGesture(from);
    await tester.pump(kLongPressTimeout + kPressTimeout);
    await gesture.moveBy(to - from + const Offset(0, 10));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await settleRealIOUntil(tester, () => outcomes().length == 4);
    expect(outcomes().where((String o) => o == 'late_correction:dairy'), hasLength(2));

    // Sharing on: striking through a never-filed Item queues its name.
    await tester.runAsync(() => SettingsService().setShareCategorisationNames(true));
    await add('Gizmo');
    await settleRealIOUntil(tester, () => outcomes().length == 5);
    // The "Sorted into" toast covers the row until it goes.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gizmo'));
    await tester.pump();
    bool shared() => File('${documents.path}/outbox.json').readAsStringSync().contains('"name": "Gizmo"');
    await settleRealIOUntil(tester, shared);
    expect(shared(), isTrue);

    services.categorisationTelemetryService.dispose();
  });
}
