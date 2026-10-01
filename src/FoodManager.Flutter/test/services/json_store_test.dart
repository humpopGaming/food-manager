import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/json_store.dart';
import 'package:path/path.dart' as p;

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  const String fileName = 'store_test.json';

  setUp(() async {
    dir = await createTempDocumentsDir();
    // Pre-created so read() never needs the seed asset.
    File(p.join(dir.path, fileName)).writeAsStringSync('{"items":[]}');
  });

  Map<String, dynamic> bigDocument(int round) => <String, dynamic>{
        'round': round,
        'items': List<String>.generate(5000, (int i) => 'item $round-$i'),
      };

  test('a read while a write is in flight always sees a complete document', () async {
    final JsonStore writer = JsonStore(fileName: fileName, seedAssetPath: 'unused');
    final JsonStore reader = JsonStore(fileName: fileName, seedAssetPath: 'unused');

    for (int round = 0; round < 30; round++) {
      bool writing = true;
      final Future<void> write = writer.update((Map<String, dynamic> doc) async {
        doc
          ..clear()
          ..addAll(bigDocument(round));
      }).whenComplete(() => writing = false);

      // Keep reading for the whole time the write is in flight.
      int reads = 0;
      while (writing) {
        final Map<String, dynamic> doc = await reader.read();
        expect(doc['items'], isA<List<dynamic>>());
        reads++;
      }
      await write;
      expect(reads, greaterThan(0));
    }

    expect((await reader.read())['round'], 29);
  });
}
