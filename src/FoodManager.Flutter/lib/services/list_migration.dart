import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// One-time, idempotent startup migration from the pre-006 single-implicit-list
/// world to `lists.json` (research.md §6).
///
/// - If `lists.json` already exists, this is a no-op (already migrated, or a
///   fresh install already seeded from the bundled asset).
/// - If it doesn't exist and a legacy `shopping-list.json` does, wraps its
///   items (plus the current global category order) into one new list named
///   "Shopping List" (FR-009) — preserving every item, without data loss.
/// - If neither exists, does nothing: `lists.json`'s bundled seed asset (the
///   fresh-install default list "My List") is used the first time
///   [ListRepository] reads it (FR-023).
class ListMigration {
  static const Uuid _uuid = Uuid();

  Future<void> run() async {
    final Directory dir = await getApplicationDocumentsDirectory();
    final File listsFile = File(p.join(dir.path, 'lists.json'));
    if (listsFile.existsSync()) {
      return;
    }

    final File legacyFile = File(p.join(dir.path, 'shopping-list.json'));
    if (!legacyFile.existsSync()) {
      return;
    }

    final Map<String, dynamic> legacyDoc = jsonDecode(await legacyFile.readAsString()) as Map<String, dynamic>;
    final List<dynamic> legacyItems = legacyDoc['items'] as List<dynamic>? ?? <dynamic>[];

    final File categoriesFile = File(p.join(dir.path, 'categories.json'));
    List<String> categoryOrder = <String>[];
    if (categoriesFile.existsSync()) {
      final Map<String, dynamic> categoriesDoc = jsonDecode(await categoriesFile.readAsString()) as Map<String, dynamic>;
      final List<dynamic> categories = categoriesDoc['categories'] as List<dynamic>? ?? <dynamic>[];
      categoryOrder = categories.map((dynamic c) => (c as Map<String, dynamic>)['id'] as String).toList();
    }

    final DateTime now = DateTime.now().toUtc();
    final Map<String, dynamic> migratedList = <String, dynamic>{
      'id': _uuid.v4(),
      'name': 'Shopping List',
      'displayOrder': 0,
      'categoryOrder': categoryOrder,
      'items': legacyItems,
      'householdId': null,
      'ownerDeviceId': null,
      'createdAt': now.toIso8601String(),
      'updatedAt': now.toIso8601String(),
    };

    await listsFile.create(recursive: true);
    await listsFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
        'lists': <Map<String, dynamic>>[migratedList],
      }),
    );
  }
}
