import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/category_keys.dart';

void main() {
  test('each of the ten built-in ids has its fixed key, whatever its current name', () {
    final List<dynamic> categories =
        (jsonDecode(File('assets/data/categories.json').readAsStringSync()) as Map<String, dynamic>)['categories']
            as List<dynamic>;
    expect(categories.map((dynamic c) => categoryKeyFor((c as Map<String, dynamic>)['id'] as String)), <String>[
      'produce', 'dairy', 'bakery', 'meat_and_fish', 'tinned_and_jarred', //
      'frozen', 'drinks', 'snacks', 'household', 'uncategorised',
    ]);
  });

  test('any other id is custom', () {
    expect(categoryKeyFor('6f1f0d5e-7b0a-4a53-9d7e-1f0d5e7b0a4a'), 'custom');
  });

  test('Category count buckets', () {
    expect(<int>[1, 5, 6, 10, 11, 20, 21].map(categoriesBucket),
        <String>['1-5', '1-5', '6-10', '6-10', '11-20', '11-20', '21+']);
  });

  test('stored correction count buckets', () {
    expect(<int>[0, 1, 10, 11, 50, 51, 200, 201].map(correctionsBucket),
        <String>['0', '1-10', '1-10', '11-50', '11-50', '51-200', '51-200', '201+']);
  });
}
