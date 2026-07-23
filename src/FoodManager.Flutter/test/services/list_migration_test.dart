import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/list_migration.dart';

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('wraps a legacy shopping-list.json into one list named "Shopping List"', () async {
    final Directory dir = await createTempDocumentsDir();
    final File legacy = File('${dir.path}/shopping-list.json');
    await legacy.writeAsString(jsonEncode(<String, dynamic>{
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'a1',
          'name': 'Milk',
          'categoryId': 'cat-1',
          'source': 'Manual',
          'isPurchased': false,
          'createdAt': '2026-05-18T08:00:00Z',
          'updatedAt': '2026-05-18T08:00:00Z',
        },
      ],
    }));
    final File categories = File('${dir.path}/categories.json');
    await categories.writeAsString(jsonEncode(<String, dynamic>{
      'categories': <Map<String, dynamic>>[
        <String, dynamic>{'id': 'cat-1', 'name': 'Dairy'},
        <String, dynamic>{'id': 'cat-2', 'name': 'Produce'},
      ],
    }));

    await ListMigration().run();

    final File listsFile = File('${dir.path}/lists.json');
    expect(listsFile.existsSync(), isTrue);
    final Map<String, dynamic> doc = jsonDecode(await listsFile.readAsString()) as Map<String, dynamic>;
    final List<dynamic> lists = doc['lists'] as List<dynamic>;
    expect(lists, hasLength(1));
    final Map<String, dynamic> migrated = lists.single as Map<String, dynamic>;
    expect(migrated['name'], 'Shopping List');
    expect(migrated['items'], hasLength(1));
    expect((migrated['items'] as List<dynamic>).single, containsPair('name', 'Milk'));
    expect(migrated['categoryOrder'], <String>['cat-1', 'cat-2']);
    expect(migrated['householdId'], isNull);
  });

  test('does nothing when lists.json already exists', () async {
    final Directory dir = await createTempDocumentsDir();
    final File listsFile = File('${dir.path}/lists.json');
    const String existingContent = '{"lists": [{"id": "existing"}]}';
    await listsFile.writeAsString(existingContent);
    final File legacy = File('${dir.path}/shopping-list.json');
    await legacy.writeAsString(jsonEncode(<String, dynamic>{'items': <dynamic>[]}));

    await ListMigration().run();

    expect(await listsFile.readAsString(), existingContent);
  });

  test('does nothing when neither lists.json nor a legacy shopping-list.json exists', () async {
    final Directory dir = await createTempDocumentsDir();

    await ListMigration().run();

    expect(File('${dir.path}/lists.json').existsSync(), isFalse);
  });
}
